import FermataCore
import Foundation
import Observation

public nonisolated enum SweepFilter: CaseIterable, Hashable, Sendable {
    case mostMail, neverOpened, beingWatched, stillMailing

    public var title: String {
        switch self {
        case .mostMail: "Most mail first"
        case .neverOpened: "Never opened"
        case .beingWatched: "Being watched"
        case .stillMailing: "Still mailing"
        }
    }
}

public nonisolated enum ChipTone: Hashable, Sendable { case neutral, watch, good, bad }

/// One sender as the table draws it.
public struct SubscriptionRowItem: Identifiable, Equatable {
    public let id: ListSubscription.ID
    public let name: String
    public let secondary: String
    public let accountLabel: String
    public let accountColorHex: String
    public let count: Int
    public let openedLabel: String
    public let howLabel: String
    public let statusLabel: String
    public let tone: ChipTone
    public let isSelected: Bool
    public let isLocked: Bool
}

/// The Subscriptions screen's state: selection, sweep and filters (Subscriptions.dc.html,
/// spec section 7). Phase 0 changes statuses in memory only; the outbox arrives in phase 6.
@Observable public final class SweepModel {
    public struct Stats: Equatable { public let senders: Int; public let mails: Int; public let neverOpened: Int }
    public struct LastSweep: Equatable { public let title: String; public let asked: Int; public let quiet: Int; public let watching: Int; public let stillMailing: Int }

    public var filter: SweepFilter = .mostMail
    public var alsoArchive = true
    public private(set) var hasRun = false
    private var selected: Set<ListSubscription.ID>
    private var before: (subscriptions: [ListSubscription], selected: Set<ListSubscription.ID>)?
    private let model: AppModel

    public init(model: AppModel) {
        self.model = model
        // The mock's ticks, as fixture state: whether to pre-tick at all is open (spec section 7).
        selected = Set(model.screens.sweepPreselected)
    }

    public var rows: [SubscriptionRowItem] {
        let accounts = Dictionary(uniqueKeysWithValues: model.accounts.map { ($0.id, $0) })
        return model.subscriptions
            .filter { subscription in
                switch filter {
                case .mostMail: true
                case .neverOpened: subscription.openedCount30Days == 0
                case .beingWatched: subscription.status == .watching
                case .stillMailing: subscription.status == .stillMailing
                }
            }
            .sorted { $0.mailCount30Days > $1.mailCount30Days }
            .map { subscription in
                let (status, tone) = status(of: subscription)
                let account = accounts[subscription.accountID]
                return SubscriptionRowItem(
                    id: subscription.id,
                    name: subscription.name,
                    secondary: subscription.method == .blockOnly ? "Failed authentication" : subscription.senderAddress,
                    accountLabel: account?.displayName ?? "",
                    accountColorHex: account?.colorHex ?? AccountColours.unknown,
                    count: subscription.mailCount30Days,
                    openedLabel: "\(subscription.openedCount30Days) of \(subscription.mailCount30Days)",
                    howLabel: Self.how(subscription),
                    statusLabel: status,
                    tone: tone,
                    isSelected: selected.contains(subscription.id),
                    isLocked: hasRun || isLocked(subscription))
            }
    }

    public var stats: Stats {
        let all = model.subscriptions
        return Stats(
            senders: all.count,
            mails: all.reduce(0) { $0 + $1.mailCount30Days },
            neverOpened: all.reduce(0) { $0 + $1.mailCount30Days - $1.openedCount30Days })
    }

    /// The senders asked on the most recent day before today.
    public var lastSweep: LastSweep? {
        let calendar = model.calendar
        let today = calendar.startOfDay(for: model.now)
        let asked = model.subscriptions.compactMap { subscription -> (ListSubscription, Date)? in
            guard let requested = subscription.requestedAt else { return nil }
            let day = calendar.startOfDay(for: requested)
            return day < today ? (subscription, day) : nil
        }
        guard let latest = asked.map(\.1).max() else { return nil }
        let senders = asked.filter { $0.1 == latest }.map(\.0)
        return LastSweep(
            title: "Last sweep · \(AppFormat.format(latest, "d MMM", calendar))",
            asked: senders.count,
            quiet: senders.filter { $0.status == .quiet }.count,
            watching: senders.filter { $0.status == .watching }.count,
            stillMailing: senders.filter { $0.status == .stillMailing }.count)
    }

    public var canRun: Bool { !hasRun && !selectedSenders.isEmpty }

    public var actionLabel: String {
        let count = selectedSenders.count
        return count == 0 ? "Select senders to unsubscribe" : "Unsubscribe from \(count) \(count == 1 ? "sender" : "senders")"
    }

    public var doneLabel: String {
        let count = before?.selected.count ?? 0
        return "Asked \(count) \(count == 1 ? "sender" : "senders"). Fermata checks back on \(AppFormat.format(watchEnd, "d MMM", model.calendar))."
    }

    public func toggle(_ id: ListSubscription.ID) {
        guard !hasRun, let subscription = model.subscriptions.first(where: { $0.id == id }), !isLocked(subscription) else { return }
        if selected.contains(id) { selected.remove(id) } else { selected.insert(id) }
    }

    /// Marks the selected senders as asked and watched for `Policy.unsubscribeWatchDays`.
    public func run() {
        guard canRun else { return }
        let chosen = Set(selectedSenders.map(\.id))
        before = (model.subscriptions, chosen)
        for index in model.subscriptions.indices where chosen.contains(model.subscriptions[index].id) {
            model.subscriptions[index].status = .watching
            model.subscriptions[index].requestedAt = model.now
            model.subscriptions[index].watchUntil = watchEnd
            model.subscriptions[index].modifiedAt = model.now
        }
        hasRun = true
    }

    public func showBefore() {
        guard let before else { return }
        model.subscriptions = before.subscriptions
        selected = before.selected
        self.before = nil
        hasRun = false
    }

    private var selectedSenders: [ListSubscription] {
        model.subscriptions.filter { selected.contains($0.id) && !isLocked($0) }
    }

    private var watchEnd: Date {
        model.calendar.date(byAdding: .day, value: Policy.unsubscribeWatchDays, to: model.now) ?? model.now
    }

    private func isLocked(_ subscription: ListSubscription) -> Bool {
        switch (subscription.method, subscription.status) {
        case (.blockOnly, _), (.notAutomated, _), (_, .watching), (_, .stillMailing): true
        default: false
        }
    }

    private static func how(_ subscription: ListSubscription) -> String {
        switch subscription.method {
        case .oneClick: "One click"
        case .byEmail: "By email"
        case .notAutomated: subscription.unsubscribeURI == nil ? "No header" : "Web page"
        case .blockOnly: "Never ask"
        }
    }

    /// First match wins (plan, task 0.8, sweep rules).
    private func status(of subscription: ListSubscription) -> (String, ChipTone) {
        let calendar = model.calendar
        if subscription.method == .blockOnly { return ("Block only", .bad) }
        if subscription.method == .notAutomated { return ("Not automated · open page", .neutral) }
        switch subscription.status {
        case .watching:
            guard let requested = subscription.requestedAt else { return ("Being watched", .watch) }
            if calendar.isDate(requested, inSameDayAs: model.now) {
                let until = subscription.watchUntil ?? watchEnd
                return ("Asked today · watching to \(AppFormat.format(until, "d MMM", calendar))", .watch)
            }
            let day = calendar.dateComponents([.day], from: calendar.startOfDay(for: requested), to: calendar.startOfDay(for: model.now)).day ?? 0
            return ("Asked \(AppFormat.format(requested, "d MMM", calendar)) · day \(day) of \(Policy.unsubscribeWatchDays)", .watch)
        case .stillMailing: return ("Still mailing · skips inbox", .bad)
        case .quiet: return ("Quiet", .good)
        case .failed: return ("Failed", .bad)
        case .active:
            // Display only: this label selects nothing (pre-ticking is an open decision).
            if subscription.mailCount30Days > 0 && subscription.openedCount30Days * 2 >= subscription.mailCount30Days {
                return ("You read these", .good)
            }
            return ("Ready", .neutral)
        }
    }
}
