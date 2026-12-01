import Foundation

/// One tool call an agent made, shown as the trail in approvals (spec section 5, `agent_activity`).
public struct AgentActivity: Codable, Sendable, Hashable, Identifiable {
    public let id: UUID
    public var clientID: UUID
    public var tool: String
    public var accountID: UUID?
    /// What was asked or read: "“contract draft” · 3 threads found".
    public var summary: String
    /// The queued action this call led to. Phase 0 fixtures set it; phase 7 decides how it is recorded.
    public var outboxActionID: UUID?
    public var at: Date

    public init(id: UUID, clientID: UUID, tool: String, accountID: UUID?, summary: String, outboxActionID: UUID?, at: Date) {
        self.id = id
        self.clientID = clientID
        self.tool = tool
        self.accountID = accountID
        self.summary = summary
        self.outboxActionID = outboxActionID
        self.at = at
    }
}
