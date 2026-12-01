import Foundation

/// A skip-inbox or block rule, applied by the sync engine on arrival (spec section 5, `sender_rule`).
public struct SenderRule: Codable, Sendable, Hashable, Identifiable {
    public enum Action: String, Codable, Sendable, Hashable {
        case skipInbox, block
    }

    public let id: UUID
    /// nil applies the rule to every account.
    public var accountID: UUID?
    public var senderAddress: String?
    public var listID: String?
    public var action: Action
    public var createdAt: Date
    public var modifiedAt: Date

    public init(
        id: UUID, accountID: UUID?, senderAddress: String?, listID: String?, action: Action,
        createdAt: Date, modifiedAt: Date
    ) {
        self.id = id
        self.accountID = accountID
        self.senderAddress = senderAddress
        self.listID = listID
        self.action = action
        self.createdAt = createdAt
        self.modifiedAt = modifiedAt
    }
}
