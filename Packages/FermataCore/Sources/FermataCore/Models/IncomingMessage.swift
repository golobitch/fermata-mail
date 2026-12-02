import Foundation

/// One copy of a message as a backend reports it, before the store gives it an identity
/// (task 1.1; the sync engine fills these from `MailChangeSet`s in task 1.6).
public struct IncomingMessage: Sendable, Hashable {
    /// This copy's `RemoteMessage.ID` raw value; the engine hands it back to `fetchBody`.
    public var remoteUID: String
    /// The RFC 5322 Message-ID, or `nil` when the message has none.
    public var messageIDHeader: String?
    public var inReplyTo: String?
    public var references: [String]
    /// Gmail's thread ID (phase 3); `nil` for IMAP, which threads by headers.
    public var providerThreadID: String?
    public var from: EmailAddress
    public var to: [EmailAddress]
    public var cc: [EmailAddress]
    /// Where replies go, when the message names it (final review I7).
    public var replyTo: [EmailAddress] = []
    public var subject: String
    public var snippet: String
    public var date: Date
    public var isRead: Bool
    public var isFlagged: Bool
    public var listUnsubscribe: String?
    public var listUnsubscribePost: String?
    public var listID: String?
    public var authentication: Message.AuthenticationResult?

    public init(
        remoteUID: String, messageIDHeader: String?, inReplyTo: String?, references: [String],
        providerThreadID: String?, from: EmailAddress, to: [EmailAddress], cc: [EmailAddress],
        subject: String, snippet: String, date: Date, isRead: Bool, isFlagged: Bool,
        listUnsubscribe: String?, listUnsubscribePost: String?, listID: String?,
        authentication: Message.AuthenticationResult?
    ) {
        self.remoteUID = remoteUID
        self.messageIDHeader = messageIDHeader
        self.inReplyTo = inReplyTo
        self.references = references
        self.providerThreadID = providerThreadID
        self.from = from
        self.to = to
        self.cc = cc
        self.subject = subject
        self.snippet = snippet
        self.date = date
        self.isRead = isRead
        self.isFlagged = isFlagged
        self.listUnsubscribe = listUnsubscribe
        self.listUnsubscribePost = listUnsubscribePost
        self.listID = listID
        self.authentication = authentication
    }
}
