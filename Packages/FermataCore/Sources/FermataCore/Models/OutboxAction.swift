import Foundation

/// A queued change, replayed in order and safe to retry (spec section 5, `outbox`;
/// PLAN.md "Interfaces between packages"). `id` is the idempotency key.
public struct OutboxAction: Codable, Sendable, Hashable, Identifiable {
    public enum Kind: Codable, Sendable, Hashable {
        case send(draftID: UUID)
        case archive(messageIDs: [UUID])
        case delete(messageIDs: [UUID])
        case flag(messageIDs: [UUID], isFlagged: Bool)
        case snooze(messageIDs: [UUID], until: Date)
        case rsvp(eventID: UUID, response: InviteResponse)
        case upsertEvent(event: EventDraft, calendarID: UUID)
        case unsubscribe(subscriptionIDs: [UUID], alsoArchive: Bool)
        /// Task 2.1: read state, a move to another mailbox, and a draft saved to the server.
        case markRead(messageIDs: [UUID], isRead: Bool)
        case move(messageIDs: [UUID], toMailboxID: UUID)
        case saveDraft(draftID: UUID)
        /// Task 2.5b: a discarded draft's copy in Drafts.
        case deleteDraft(messageIDHeader: String)
    }

    public enum Origin: Codable, Sendable, Hashable {
        case user
        case agent(clientID: UUID)
    }

    public enum State: Codable, Sendable, Hashable {
        case queued, running, done
        case failed(reason: String)
    }

    public let id: UUID
    public var accountID: UUID
    public var kind: Kind
    public var origin: Origin
    public var needsApproval: Bool
    public var approvedAt: Date?
    public var state: State
    public var createdAt: Date
    public var modifiedAt: Date
    /// Not run before this time. For a send, the end of its send delay, the preference of 0 to
    /// 120 s: counted from Send, or for an agent's send from its approval (approvedAt + the
    /// delay). After a try that failed with a transient error, the time of the next try.
    public var notBefore: Date?
    /// Claims that went back to the queue without ending in done: a transient error, a claim cut
    /// off by a stop (`requeueInterrupted`), and for a send any other error the runner catches.
    /// So a send with attempts has been claimed at least once and may have reached the server:
    /// the store's `hasBegun` and `WaitingSend.tried` rely on that.
    public var attempts: Int

    /// Queued by an agent and not yet approved in the app (spec section 8).
    public var isAwaitingApproval: Bool { needsApproval && approvedAt == nil }

    public init(
        id: UUID, accountID: UUID, kind: Kind, origin: Origin, needsApproval: Bool,
        approvedAt: Date?, state: State, createdAt: Date, modifiedAt: Date, notBefore: Date? = nil, attempts: Int = 0
    ) {
        self.id = id
        self.accountID = accountID
        self.kind = kind
        self.origin = origin
        self.needsApproval = needsApproval
        self.approvedAt = approvedAt
        self.state = state
        self.createdAt = createdAt
        self.modifiedAt = modifiedAt
        self.notBefore = notBefore
        self.attempts = attempts
    }
}
