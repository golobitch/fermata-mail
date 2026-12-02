import Foundation

/// A connected mail and calendar account (spec section 5, `account`).
public struct Account: Codable, Sendable, Hashable, Identifiable {
    /// Which backend serves the account. `.standards` is IMAP, SMTP and CalDAV.
    public enum Provider: String, Codable, Sendable, Hashable {
        case google, iCloud, standards
    }

    /// Whether the account syncs. `.needsSignIn` keeps its data until the user signs in again (RF-3).
    public enum SyncStatus: Codable, Sendable, Hashable {
        case ok
        case needsSignIn
        case failing(reason: String)
    }

    public let id: UUID
    public var provider: Provider
    /// The service as the user knows it: "Google Workspace", "iCloud", "Fastmail".
    public var serviceName: String
    /// The user's own label for the account: "Work".
    public var displayName: String
    public var address: String
    /// The person's name on mail sent from this account, set in Accounts settings; `nil`
    /// sends the bare address (owner's decision, 2026-12-02).
    public var senderName: String?
    public var colorHex: String
    public var syncsMail: Bool
    public var syncsCalendar: Bool
    /// Agents may search and read this account. Off for every new account (spec section 8).
    public var agentRead: Bool
    /// Agents may queue changes for this account. Off for every new account (spec section 8).
    public var agentQueue: Bool
    public var lastSyncedAt: Date?
    public var syncStatus: SyncStatus

    public init(
        id: UUID, provider: Provider, serviceName: String, displayName: String, address: String,
        colorHex: String, syncsMail: Bool, syncsCalendar: Bool,
        agentRead: Bool = false, agentQueue: Bool = false, lastSyncedAt: Date? = nil,
        syncStatus: SyncStatus = .ok, senderName: String? = nil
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
        self.syncStatus = syncStatus
        self.senderName = senderName
    }
}
