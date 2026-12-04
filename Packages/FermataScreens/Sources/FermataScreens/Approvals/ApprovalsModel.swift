import FermataCore
import Foundation
import Observation

/// One queued action in the Needs approval list (Approvals.dc.html).
public struct ApprovalItem: Identifiable, Equatable {
    public let id: OutboxAction.ID
    public let kindLabel: String
    public let timeLabel: String
    public let title: String
    public let detail: String
    public let agentName: String
    public let accountLabel: String
    public let systemImage: String
}

/// One call in "How this got here".
public struct TrailEntry: Equatable {
    public let time: String
    public let tool: String
    public let detail: String
    public let isQueueCall: Bool
}

/// One line of "This agent may".
public struct AgentRight: Equatable {
    public let label: String
    public let allowed: Bool
}

/// The review pane and trail for one queued action.
public struct ApprovalReview: Equatable {
    public enum Content: Equatable {
        case draft(from: String, to: String, subject: String, paragraphs: [String])
        case event(title: String, when: String, calendar: String)
        case archive(count: Int, description: String)
        case other(String)
    }

    public let statusLabel: String
    public let createdLine: String
    public let request: String
    public let content: Content
    public let approveLabel: String
    /// Set only while the action is approved.
    public let approvedBanner: String?
    public let trail: [TrailEntry]
    public let rights: [AgentRight]
}

/// The Needs approval screen's state (spec section 8). Approval belongs to each action
/// (RF0-4): approving one leaves the others waiting. Phase 0 sets `approvedAt` in memory;
/// the runner that sends arrives in phase 7.
@Observable public final class ApprovalsModel {
    public var selectedID: OutboxAction.ID?
    private let model: AppModel

    public init(model: AppModel) {
        self.model = model
        selectedID = nil
        selectedID = items.first?.id
    }

    /// Actions agents queued for approval, newest first.
    public var items: [ApprovalItem] {
        queued.map(item(for:))
    }

    var pendingCount: Int {
        model.outbox.filter(\.isAwaitingApproval).count
    }

    /// An approved send waits the delay set at this moment, counted from the approval (send
    /// delay, plan call 13), and the send desk lists it.
    public func approve(_ id: OutboxAction.ID) {
        guard let index = model.outbox.firstIndex(where: { $0.id == id }) else { return }
        var action = model.outbox[index]
        action.approvedAt = model.now
        action.modifiedAt = model.now
        if case .send = action.kind {
            action.notBefore = model.now.addingTimeInterval(TimeInterval(model.preferences.sendDelay.rawValue))
        }
        model.outbox[index] = action
    }

    public func undo(_ id: OutboxAction.ID) {
        guard let index = model.outbox.firstIndex(where: { $0.id == id }) else { return }
        model.outbox[index].approvedAt = nil
        model.outbox[index].modifiedAt = model.now
    }

    public func review(for id: OutboxAction.ID) -> ApprovalReview {
        guard let action = model.outbox.first(where: { $0.id == id }) else {
            return ApprovalReview(statusLabel: "", createdLine: "", request: "", content: .other(""), approveLabel: "Approve",
                                  approvedBanner: nil, trail: [], rights: [])
        }
        let calendar = model.calendar
        let item = item(for: action)
        let account = model.account(action.accountID)
        let accountName = account?.displayName ?? ""
        let note = model.screens.approvalNotes.first { $0.actionID == id }

        let content: ApprovalReview.Content
        let isDraft: Bool
        switch action.kind {
        case .send(let draftID):
            let draft = model.messages.first { $0.id == draftID }
            let text = model.body(of: draftID)?.plainText ?? draft?.snippet ?? ""
            content = .draft(
                from: account.map { "\($0.displayName) — \($0.serviceName)" } ?? "",
                to: (draft?.to ?? []).map { $0.name ?? $0.address }.joined(separator: ", "),
                subject: draft?.subject ?? "",
                paragraphs: ReadingPaneModel.paragraphs(of: text))
            isDraft = true
        case .upsertEvent(let event, let calendarID):
            content = .event(
                title: event.title,
                when: "\(AppFormat.shortDay(event.start, calendar)), \(AppFormat.timeRange(event.start, event.end, calendar))",
                calendar: "\(model.eventCalendar(calendarID)?.name ?? "Default") calendar")
            isDraft = false
        case .archive(let messageIDs):
            content = .archive(count: messageIDs.count, description: note?.title ?? item.title)
            isDraft = false
        default:
            content = .other(item.title)
            isDraft = false
        }

        let wait = model.preferences.sendDelay.approvalWait
        let banner: String? = action.approvedAt == nil ? nil
            : isDraft ? "Approved by you. Sending from \(accountName) \(wait)." : "Approved by you."
        let trail = model.agentActivity
            .filter { $0.outboxActionID == id }
            .sorted { $0.at < $1.at }
            .map { TrailEntry(time: AppFormat.time($0.at, calendar), tool: $0.tool, detail: $0.summary,
                              isQueueCall: ToolCatalog.queue.contains($0.tool)) }

        return ApprovalReview(
            statusLabel: action.approvedAt == nil ? "Waiting for you" : "Approved",
            createdLine: "\(item.kindLabel) · created by \(item.agentName) at \(AppFormat.time(action.createdAt, calendar))",
            request: note?.request ?? "",
            content: content,
            approveLabel: isDraft ? "Approve and send" : "Approve",
            approvedBanner: banner,
            trail: trail,
            rights: [
                AgentRight(label: "Search and read \(accountName) mail", allowed: account?.agentRead ?? false),
                AgentRight(label: "Queue drafts and events", allowed: account?.agentQueue ?? false),
                AgentRight(label: "Send or delete on its own", allowed: false),
            ])
    }

    private var queued: [OutboxAction] {
        model.outbox
            .filter { action in
                if case .agent = action.origin { return action.needsApproval }
                return false
            }
            .sorted { $0.createdAt > $1.createdAt }
    }

    private func item(for action: OutboxAction) -> ApprovalItem {
        let calendar = model.calendar
        let note = model.screens.approvalNotes.first { $0.actionID == action.id }
        let agent: String = {
            if case .agent(let clientID) = action.origin {
                return model.agentClients.first { $0.id == clientID }?.name ?? "An agent"
            }
            return "You"
        }()

        let kind: String, title: String, detail: String, image: String
        switch action.kind {
        case .send(let draftID):
            let draft = model.messages.first { $0.id == draftID }
            let subject = draft?.subject ?? ""
            kind = subject.hasPrefix("Re:") ? "Draft reply" : "Draft"
            title = subject
            let names = (draft?.to ?? []).map { $0.name ?? $0.address }.joined(separator: ", ")
            detail = "To \(names) · \(draft?.snippet ?? "")"
            image = "doc"
        case .upsertEvent(let event, let calendarID):
            kind = "New event"
            title = event.title
            let when = "\(AppFormat.shortDay(event.start, calendar)), \(AppFormat.timeRange(event.start, event.end, calendar))"
            detail = "\(when), on your \(model.eventCalendar(calendarID)?.name ?? "default") calendar."
            image = "calendar"
        case .archive(let messageIDs):
            kind = "Archive \(messageIDs.count) messages"
            title = ""
            detail = ""
            image = "archivebox"
        default:
            kind = "Change"
            title = ""
            detail = ""
            image = "square.and.pencil"
        }
        return ApprovalItem(
            id: action.id,
            kindLabel: kind,
            timeLabel: AppFormat.relative(action.createdAt, now: model.now, calendar),
            title: note?.title ?? title,
            detail: note?.detail ?? detail,
            agentName: agent,
            accountLabel: model.account(action.accountID)?.displayName ?? "",
            systemImage: image)
    }
}
