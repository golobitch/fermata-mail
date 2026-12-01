import Foundation

/// A conversation (spec section 5, `thread`). Named to avoid `Foundation.Thread`.
public struct MailThread: Codable, Sendable, Hashable, Identifiable {
    public let id: UUID
    public var accountID: UUID
    public var providerID: String?
    public var subject: String
    public var lastMessageAt: Date

    public init(id: UUID, accountID: UUID, providerID: String?, subject: String, lastMessageAt: Date) {
        self.id = id
        self.accountID = accountID
        self.providerID = providerID
        self.subject = subject
        self.lastMessageAt = lastMessageAt
    }
}
