import Foundation

/// An MCP client the user approved (spec section 5, `agent_client`; section 8).
/// The name is self-declared, so approval is consent, not authentication.
public struct AgentClient: Codable, Sendable, Hashable, Identifiable {
    public let id: UUID
    public var name: String
    /// What the client is: "Chat app on this Mac".
    public var detail: String
    public var approvedAt: Date
    public var lastUsedAt: Date?
    public var revokedAt: Date?

    public init(id: UUID, name: String, detail: String, approvedAt: Date, lastUsedAt: Date?, revokedAt: Date?) {
        self.id = id
        self.name = name
        self.detail = detail
        self.approvedAt = approvedAt
        self.lastUsedAt = lastUsedAt
        self.revokedAt = revokedAt
    }
}
