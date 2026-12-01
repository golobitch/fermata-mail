import Foundation

/// A message put away until a time (spec section 5: Fermata-only state, so a UUID key and a
/// modified-at). It names its message by account and RFC 5322 Message-ID, which survive a mailbox
/// resync (RF-2) and are the same on every device (v2), unlike a local message ID.
public struct Snooze: Codable, Sendable, Hashable, Identifiable {
    public let id: UUID
    public var accountID: UUID
    /// The message's RFC 5322 Message-ID header.
    public var messageIDHeader: String
    public var until: Date
    public var modifiedAt: Date

    public init(id: UUID, accountID: UUID, messageIDHeader: String, until: Date, modifiedAt: Date) {
        self.id = id
        self.accountID = accountID
        self.messageIDHeader = messageIDHeader
        self.until = until
        self.modifiedAt = modifiedAt
    }
}
