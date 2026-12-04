import FermataCore
import Foundation

/// The numbers in the Mail sidebar, computed from the models.
public struct SidebarCounts: Equatable {
    public let allInboxesUnread: Int
    public let today: Int
    public let flagged: Int
    public let drafts: Int
    public let unreadByAccount: [Account.ID: Int]
    public let subscriptions: Int
    public let needsApproval: Int
    /// The Outbox's rows: every send waiting, being tried again or failed. The favourite shows
    /// only while there is one (spec section 14).
    public let outbox: Int
    public let syncFooter: String

    public init(model: AppModel) {
        let inboxes = model.mailboxes.filter { $0.role == .inbox }
        let inboxIDs = Set(inboxes.map(\.id))
        let draftIDs = model.mailboxIDs(role: .drafts)
        let inInbox = model.messages.filter { !inboxIDs.isDisjoint(with: $0.mailboxIDs) }

        allInboxesUnread = inboxes.reduce(0) { $0 + $1.unreadCount }
        unreadByAccount = inboxes.reduce(into: [:]) { $0[$1.accountID, default: 0] += $1.unreadCount }
        let today = model.calendar.dateInterval(of: .day, for: model.now)
        self.today = inInbox.filter { today?.contains($0.date) == true && $0.date != today?.end }.count
        flagged = inInbox.filter(\.isFlagged).count
        drafts = model.messages.filter { !draftIDs.isDisjoint(with: $0.mailboxIDs) }.count
        subscriptions = model.subscriptions.count
        needsApproval = model.outbox.filter(\.isAwaitingApproval).count
        outbox = model.sendDesk.sends.count

        let count = model.accounts.count
        let noun = count == 1 ? "account" : "accounts"
        if let oldest = model.accounts.compactMap(\.lastSyncedAt).min() {
            syncFooter = "\(count) \(noun) synced \(AppFormat.relative(oldest, now: model.now, model.calendar))"
        } else {
            syncFooter = "\(count) \(noun), not synced yet"
        }
    }
}
