import Foundation

/// A sync cursor per account and mailbox or calendar (spec section 5, `sync_state`).
public struct SyncState: Codable, Sendable, Hashable, Identifiable {
    public let id: UUID
    public var accountID: UUID
    public var mailboxID: UUID?
    public var calendarID: UUID?
    /// Gmail history ID, or IMAP UIDVALIDITY and MODSEQ, encoded by the backend.
    public var cursor: String
    public var updatedAt: Date

    public init(id: UUID, accountID: UUID, mailboxID: UUID?, calendarID: UUID?, cursor: String, updatedAt: Date) {
        self.id = id
        self.accountID = accountID
        self.mailboxID = mailboxID
        self.calendarID = calendarID
        self.cursor = cursor
        self.updatedAt = updatedAt
    }
}
