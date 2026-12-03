import Foundation

// The Gmail API's JSON, as far as Fermata reads it (task 3.3a). Field names are Google's.

/// `users.getProfile`.
struct GmailProfile: Decodable, Sendable {
    var historyId: String
}

/// `users.labels.list`.
struct GmailLabelList: Decodable, Sendable {
    var labels: [GmailLabel]?
}

struct GmailLabel: Decodable, Sendable {
    var id: String
    var name: String
    /// "system" or "user".
    var type: String?
}

/// `users.messages.list`: one page of IDs.
struct GmailMessageList: Decodable, Sendable {
    struct Entry: Decodable, Sendable {
        var id: String
        var threadId: String?
    }

    var messages: [Entry]?
    var nextPageToken: String?
}

/// `users.messages.get` with `format=metadata`.
struct GmailMessage: Decodable, Sendable {
    /// One part of the message's tree. `format=metadata` fills the headers only; `format=full`
    /// fills the rest (task 3.3b).
    struct Payload: Decodable, Sendable {
        var mimeType: String?
        /// Empty when the part has no file name.
        var filename: String?
        var headers: [Header]?
        var body: Body?
        var parts: [Payload]?
    }

    struct Body: Decodable, Sendable {
        /// Decoded bytes.
        var size: Int?
        /// base64url, when Gmail inlines the part.
        var data: String?
        /// Fetch the part with `messages.attachments.get` when `data` is absent.
        var attachmentId: String?
    }

    struct Header: Decodable, Sendable {
        var name: String
        var value: String
    }

    var id: String
    var threadId: String?
    var labelIds: [String]?
    /// HTML-escaped: `&#39;` for an apostrophe.
    var snippet: String?
    /// Milliseconds since 1970, as a string.
    var internalDate: String?
    /// Gmail's estimate of the whole message's size in bytes.
    var sizeEstimate: Int?
    /// base64url RFC 822 bytes, with `format=raw`.
    var raw: String?
    var payload: Payload?
}

/// `users.messages.attachments.get`.
struct GmailAttachmentBody: Decodable, Sendable {
    /// base64url.
    var data: String?
}

/// `users.history.list`: one page of changes since a history ID.
struct GmailHistoryPage: Decodable, Sendable {
    var history: [GmailHistoryRecord]?
    var nextPageToken: String?
    /// The mailbox's current history ID: the next fetch starts here.
    var historyId: String
}

/// One change to the mailbox. A `message` in a label change carries its labels after the change.
struct GmailHistoryRecord: Decodable, Sendable {
    struct MessageChange: Decodable, Sendable {
        var message: Message
    }

    struct LabelChange: Decodable, Sendable {
        var message: Message
        var labelIds: [String]
    }

    struct Message: Decodable, Sendable {
        var id: String
        var labelIds: [String]?
    }

    var messagesAdded: [MessageChange]?
    var messagesDeleted: [MessageChange]?
    var labelsAdded: [LabelChange]?
    var labelsRemoved: [LabelChange]?
}

/// Google's error body: `{"error": {"code": 403, "errors": [{"reason": "…"}]}}`.
struct GmailErrorBody: Decodable {
    struct Detail: Decodable {
        var message: String?
        var errors: [Item]?
    }

    struct Item: Decodable {
        var reason: String?
    }

    var error: Detail?

    var reason: String? { error?.errors?.first?.reason }
}

/// `users.drafts.list`.
struct GmailDraftList: Decodable, Sendable {
    var drafts: [GmailDraft]?
}

/// A draft: its own ID, apart from the ID of the message inside it.
struct GmailDraft: Decodable, Sendable {
    var id: String
}
