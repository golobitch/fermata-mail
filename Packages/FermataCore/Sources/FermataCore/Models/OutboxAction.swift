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

    public init(
        id: UUID, accountID: UUID, kind: Kind, origin: Origin, needsApproval: Bool,
        approvedAt: Date?, state: State, createdAt: Date, modifiedAt: Date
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
    }
}
