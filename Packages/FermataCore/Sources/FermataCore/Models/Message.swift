import Foundation

/// One email (spec section 5, `message`), with the list headers and authentication
/// result the subscriptions sweep needs (spec section 7).
public struct Message: Codable, Sendable, Hashable, Identifiable {
    /// The provider's verdict on the sender. `.noResult` means the provider gave none.
    public enum AuthenticationResult: String, Codable, Sendable, Hashable {
        case pass, fail, noResult
    }

    public let id: UUID
    public var accountID: UUID
    public var threadID: UUID
    public var mailboxIDs: [UUID]
    public var providerID: String
    public var messageIDHeader: String
    public var from: EmailAddress
    public var to: [EmailAddress]
    public var cc: [EmailAddress]
    public var subject: String
    public var snippet: String
    public var date: Date
    public var isRead: Bool
    public var isFlagged: Bool
    public var snoozedUntil: Date?
    public var listUnsubscribe: String?
    public var listUnsubscribePost: String?
    public var listID: String?
    public var authentication: AuthenticationResult?

    public init(
        id: UUID, accountID: UUID, threadID: UUID, mailboxIDs: [UUID], providerID: String,
        messageIDHeader: String, from: EmailAddress, to: [EmailAddress], cc: [EmailAddress],
        subject: String, snippet: String, date: Date, isRead: Bool, isFlagged: Bool,
        snoozedUntil: Date? = nil, listUnsubscribe: String? = nil, listUnsubscribePost: String? = nil,
        listID: String? = nil, authentication: AuthenticationResult? = nil
    ) {
        self.id = id
        self.accountID = accountID
        self.threadID = threadID
        self.mailboxIDs = mailboxIDs
        self.providerID = providerID
        self.messageIDHeader = messageIDHeader
        self.from = from
        self.to = to
        self.cc = cc
        self.subject = subject
        self.snippet = snippet
        self.date = date
        self.isRead = isRead
        self.isFlagged = isFlagged
        self.snoozedUntil = snoozedUntil
        self.listUnsubscribe = listUnsubscribe
        self.listUnsubscribePost = listUnsubscribePost
        self.listID = listID
        self.authentication = authentication
    }
}
