import Foundation

/// A connected mail and calendar account (spec section 5, `account`).
public struct Account: Codable, Sendable, Hashable, Identifiable {
    /// Which backend serves the account. `.standards` is IMAP, SMTP and CalDAV.
    public enum Provider: String, Codable, Sendable, Hashable {
        case google, iCloud, standards
    }

    public let id: UUID
    public var provider: Provider
    /// The service as the user knows it: "Google Workspace", "iCloud", "Fastmail".
    public var serviceName: String
    /// The user's own label for the account: "Work".
    public var displayName: String
    public var address: String
    public var colorHex: String
    public var syncsMail: Bool
    public var syncsCalendar: Bool
    /// Agents may search and read this account. Off for every new account (spec section 8).
    public var agentRead: Bool
    /// Agents may queue changes for this account. Off for every new account (spec section 8).
    public var agentQueue: Bool
    public var lastSyncedAt: Date?

    public init(
        id: UUID, provider: Provider, serviceName: String, displayName: String, address: String,
        colorHex: String, syncsMail: Bool, syncsCalendar: Bool,
        agentRead: Bool = false, agentQueue: Bool = false, lastSyncedAt: Date? = nil
    ) {
        self.id = id
        self.provider = provider
        self.serviceName = serviceName
        self.displayName = displayName
        self.address = address
        self.colorHex = colorHex
        self.syncsMail = syncsMail
        self.syncsCalendar = syncsCalendar
        self.agentRead = agentRead
        self.agentQueue = agentQueue
        self.lastSyncedAt = lastSyncedAt
    }
}
