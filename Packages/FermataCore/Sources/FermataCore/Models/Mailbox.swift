import Foundation

/// A folder or Gmail label (spec section 5, `mailbox`). A message can sit in several.
public struct Mailbox: Codable, Sendable, Hashable, Identifiable {
    public enum Role: String, Codable, Sendable, Hashable {
        case inbox, sent, drafts, archive, trash, junk
    }

    public let id: UUID
    public var accountID: UUID
    public var name: String
    public var role: Role?
    public var providerID: String
    /// Unread count as reported by the provider, which can exceed the messages held locally.
    public var unreadCount: Int

    public init(id: UUID, accountID: UUID, name: String, role: Role?, providerID: String, unreadCount: Int) {
        self.id = id
        self.accountID = accountID
        self.name = name
        self.role = role
        self.providerID = providerID
        self.unreadCount = unreadCount
    }
}
