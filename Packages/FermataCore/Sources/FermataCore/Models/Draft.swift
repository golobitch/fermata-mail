import Foundation

/// A file attached to a draft, kept on disk while the draft lives (task 2.5c).
public struct DraftAttachment: Codable, Sendable, Hashable, Identifiable {
    public let id: UUID
    public var filename: String
    public var mimeType: String
    public var byteCount: Int
    public var localPath: String

    public init(id: UUID, filename: String, mimeType: String, byteCount: Int, localPath: String) {
        self.id = id
        self.filename = filename
        self.mimeType = mimeType
        self.byteCount = byteCount
        self.localPath = localPath
    }
}

/// What the compose window edits (task 2.5b). `messageIDHeader` stays the same across saves, so
/// the copy in Drafts is replaced and a send can be found in Sent (RF-1).
public struct Draft: Codable, Sendable, Hashable, Identifiable {
    public let id: UUID
    public var accountID: UUID
    public var messageIDHeader: String
    public var to: [EmailAddress]
    public var cc: [EmailAddress]
    public var bcc: [EmailAddress]
    public var subject: String
    public var html: String
    public var plainText: String
    public var attachments: [DraftAttachment]
    public var inReplyTo: String?
    public var references: [String]
    public var modifiedAt: Date

    public init(
        id: UUID, accountID: UUID, messageIDHeader: String, to: [EmailAddress], cc: [EmailAddress], bcc: [EmailAddress],
        subject: String, html: String, plainText: String, attachments: [DraftAttachment], inReplyTo: String?,
        references: [String], modifiedAt: Date
    ) {
        self.id = id
        self.accountID = accountID
        self.messageIDHeader = messageIDHeader
        self.to = to
        self.cc = cc
        self.bcc = bcc
        self.subject = subject
        self.html = html
        self.plainText = plainText
        self.attachments = attachments
        self.inReplyTo = inReplyTo
        self.references = references
        self.modifiedAt = modifiedAt
    }
}
