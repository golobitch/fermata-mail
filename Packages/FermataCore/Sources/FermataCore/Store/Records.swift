import Foundation
import GRDB

// Rows as the database holds them, and their conversion to the public models. Only the store
// uses these; everything outside FermataCore sees the models.

struct AccountRecord: Codable, FetchableRecord, PersistableRecord {
    static let databaseTableName = "account"
    var id: UUID
    var provider: Account.Provider
    var serviceName: String
    var displayName: String
    var address: String
    var colorHex: String
    var syncsMail: Bool
    var syncsCalendar: Bool
    var agentRead: Bool
    var agentQueue: Bool
    var lastSyncedAt: Date?
    var syncStatus: Account.SyncStatus
    var senderName: String?

    enum CodingKeys: String, CodingKey {
        case id, provider, address
        case senderName = "sender_name"
        case serviceName = "service_name", displayName = "display_name", colorHex = "color_hex"
        case syncsMail = "syncs_mail", syncsCalendar = "syncs_calendar"
        case agentRead = "agent_read", agentQueue = "agent_queue"
        case lastSyncedAt = "last_synced_at", syncStatus = "sync_status"
    }

    init(_ account: Account) {
        id = account.id
        provider = account.provider
        serviceName = account.serviceName
        displayName = account.displayName
        address = account.address
        colorHex = account.colorHex
        syncsMail = account.syncsMail
        syncsCalendar = account.syncsCalendar
        agentRead = account.agentRead
        agentQueue = account.agentQueue
        lastSyncedAt = account.lastSyncedAt
        syncStatus = account.syncStatus
        senderName = account.senderName
    }

    var model: Account {
        Account(
            id: id, provider: provider, serviceName: serviceName, displayName: displayName, address: address,
            colorHex: colorHex, syncsMail: syncsMail, syncsCalendar: syncsCalendar, agentRead: agentRead,
            agentQueue: agentQueue, lastSyncedAt: lastSyncedAt, syncStatus: syncStatus, senderName: senderName)
    }
}

struct MailboxRecord: Codable, FetchableRecord, PersistableRecord {
    static let databaseTableName = "mailbox"
    var id: UUID
    var accountID: UUID
    var name: String
    var role: Mailbox.Role?
    var providerID: String
    var unreadCount: Int

    enum CodingKeys: String, CodingKey {
        case id, name, role
        case accountID = "account_id", providerID = "provider_id", unreadCount = "unread_count"
    }

    init(_ mailbox: Mailbox) {
        id = mailbox.id
        accountID = mailbox.accountID
        name = mailbox.name
        role = mailbox.role
        providerID = mailbox.providerID
        unreadCount = mailbox.unreadCount
    }

    var model: Mailbox {
        Mailbox(id: id, accountID: accountID, name: name, role: role, providerID: providerID, unreadCount: unreadCount)
    }
}

struct ThreadRecord: Codable, FetchableRecord, PersistableRecord {
    static let databaseTableName = "thread"
    var id: UUID
    var accountID: UUID
    var providerID: String?
    var subject: String
    var lastMessageAt: Date

    enum CodingKeys: String, CodingKey {
        case id, subject
        case accountID = "account_id", providerID = "provider_id", lastMessageAt = "last_message_at"
    }

    var model: MailThread {
        MailThread(id: id, accountID: accountID, providerID: providerID, subject: subject, lastMessageAt: lastMessageAt)
    }
}

struct MessageRecord: Codable, FetchableRecord, PersistableRecord {
    static let databaseTableName = "message"
    var id: UUID
    var accountID: UUID
    var threadID: UUID
    var providerID: String
    /// `nil` when the message has no Message-ID header; the model shows it as "".
    var messageIDHeader: String?
    var fromAddress: EmailAddress
    var toAddresses: [EmailAddress]
    var ccAddresses: [EmailAddress]
    var replyTo: [EmailAddress]?
    var subject: String
    var snippet: String
    var date: Date
    var isRead: Bool
    var isFlagged: Bool
    var listUnsubscribe: String?
    var listUnsubscribePost: String?
    var listID: String?
    var authentication: Message.AuthenticationResult?

    enum CodingKeys: String, CodingKey {
        case id, subject, snippet, date, authentication
        case accountID = "account_id", threadID = "thread_id", providerID = "provider_id"
        case messageIDHeader = "message_id_header", fromAddress = "from_address"
        case toAddresses = "to_addresses", ccAddresses = "cc_addresses", replyTo = "reply_to"
        case isRead = "is_read", isFlagged = "is_flagged"
        case listUnsubscribe = "list_unsubscribe", listUnsubscribePost = "list_unsubscribe_post", listID = "list_id"
    }

    init(id: UUID, accountID: UUID, threadID: UUID, incoming: IncomingMessage) {
        self.id = id
        self.accountID = accountID
        self.threadID = threadID
        providerID = incoming.remoteUID
        messageIDHeader = incoming.messageIDHeader
        fromAddress = incoming.from
        toAddresses = incoming.to
        ccAddresses = incoming.cc
        replyTo = incoming.replyTo.isEmpty ? nil : incoming.replyTo
        subject = incoming.subject
        snippet = incoming.snippet
        date = incoming.date
        isRead = incoming.isRead
        isFlagged = incoming.isFlagged
        listUnsubscribe = incoming.listUnsubscribe
        listUnsubscribePost = incoming.listUnsubscribePost
        listID = incoming.listID
        authentication = incoming.authentication
    }

    func model(mailboxIDs: [UUID]) -> Message {
        Message(
            id: id, accountID: accountID, threadID: threadID, mailboxIDs: mailboxIDs, providerID: providerID,
            messageIDHeader: messageIDHeader ?? "", from: fromAddress, to: toAddresses, cc: ccAddresses,
            subject: subject, snippet: snippet, date: date, isRead: isRead, isFlagged: isFlagged,
            listUnsubscribe: listUnsubscribe, listUnsubscribePost: listUnsubscribePost, listID: listID,
            authentication: authentication, replyTo: replyTo)
    }
}

struct MessageMailboxRecord: Codable, FetchableRecord, PersistableRecord {
    static let databaseTableName = "message_mailbox"
    var messageID: UUID
    var mailboxID: UUID
    var remoteUID: String
    var resyncGeneration: Int?

    enum CodingKeys: String, CodingKey {
        case messageID = "message_id", mailboxID = "mailbox_id", remoteUID = "remote_uid", resyncGeneration = "resync_generation"
    }
}

struct MessageReferenceRecord: Codable, FetchableRecord, PersistableRecord {
    static let databaseTableName = "message_reference"
    var messageID: UUID
    var header: String

    enum CodingKeys: String, CodingKey {
        case header
        case messageID = "message_id"
    }
}

struct MessageBodyRecord: Codable, FetchableRecord, PersistableRecord {
    static let databaseTableName = "message_body"
    var id: UUID
    var messageID: UUID
    var plainText: String?
    var sanitizedHTML: String?

    enum CodingKeys: String, CodingKey {
        case id
        case messageID = "message_id", plainText = "plain_text", sanitizedHTML = "sanitized_html"
    }

    init(_ body: MessageBody) {
        id = body.id
        messageID = body.messageID
        plainText = body.plainText
        sanitizedHTML = body.sanitizedHTML
    }

    var model: MessageBody {
        MessageBody(id: id, messageID: messageID, plainText: plainText, sanitizedHTML: sanitizedHTML)
    }
}

struct AttachmentRecord: Codable, FetchableRecord, PersistableRecord {
    static let databaseTableName = "attachment"
    var id: UUID
    var messageID: UUID
    var filename: String
    var mimeType: String
    var byteCount: Int
    var localPath: String?
    var partRef: String?

    enum CodingKeys: String, CodingKey {
        case id, filename
        case messageID = "message_id", mimeType = "mime_type", byteCount = "byte_count", localPath = "local_path", partRef = "part_ref"
    }

    init(_ attachment: Attachment) {
        id = attachment.id
        messageID = attachment.messageID
        filename = attachment.filename
        mimeType = attachment.mimeType
        byteCount = attachment.byteCount
        localPath = attachment.localPath
        partRef = attachment.partRef
    }

    var model: Attachment {
        Attachment(id: id, messageID: messageID, filename: filename, mimeType: mimeType, byteCount: byteCount, localPath: localPath,
                   partRef: partRef)
    }
}

struct SyncStateRecord: Codable, FetchableRecord, PersistableRecord {
    static let databaseTableName = "sync_state"
    var id: UUID
    var accountID: UUID
    var mailboxID: UUID?
    var calendarID: UUID?
    var cursor: String
    var resyncGeneration: Int
    var updatedAt: Date

    enum CodingKeys: String, CodingKey {
        case id, cursor
        case accountID = "account_id", mailboxID = "mailbox_id", calendarID = "calendar_id"
        case resyncGeneration = "resync_generation", updatedAt = "updated_at"
    }

    var model: SyncState {
        SyncState(id: id, accountID: accountID, mailboxID: mailboxID, calendarID: calendarID, cursor: cursor, updatedAt: updatedAt)
    }
}

struct SnoozeRecord: Codable, FetchableRecord, PersistableRecord {
    static let databaseTableName = "snooze"
    var id: UUID
    var accountID: UUID
    var messageIDHeader: String
    var until: Date
    var modifiedAt: Date

    enum CodingKeys: String, CodingKey {
        case id, until
        case accountID = "account_id", messageIDHeader = "message_id_header", modifiedAt = "modified_at"
    }

    init(_ snooze: Snooze) {
        id = snooze.id
        accountID = snooze.accountID
        messageIDHeader = snooze.messageIDHeader
        until = snooze.until
        modifiedAt = snooze.modifiedAt
    }

    var model: Snooze {
        Snooze(id: id, accountID: accountID, messageIDHeader: messageIDHeader, until: until, modifiedAt: modifiedAt)
    }
}

/// Task 2.1: one queued action. `state` is "queued", "running", "done" or "failed", with
/// `failure_reason` beside it, so the queue can be filtered in SQL.
struct OutboxRecord: Codable, FetchableRecord, PersistableRecord {
    static let databaseTableName = "outbox"
    var id: UUID
    var accountID: UUID
    var position: Int64
    var kind: OutboxAction.Kind
    var origin: OutboxAction.Origin
    var needsApproval: Bool
    var approvedAt: Date?
    var state: String
    var failureReason: String?
    var notBefore: Date?
    var attempts: Int
    var createdAt: Date
    var modifiedAt: Date

    enum CodingKeys: String, CodingKey {
        case id, position, kind, origin, state, attempts
        case accountID = "account_id", needsApproval = "needs_approval", approvedAt = "approved_at"
        case failureReason = "failure_reason", notBefore = "not_before", createdAt = "created_at", modifiedAt = "modified_at"
    }

    static func state(_ state: OutboxAction.State) -> (name: String, reason: String?) {
        switch state {
        case .queued: ("queued", nil)
        case .running: ("running", nil)
        case .done: ("done", nil)
        case .failed(let reason): ("failed", reason)
        }
    }

    init(_ action: OutboxAction, position: Int64) {
        id = action.id
        accountID = action.accountID
        self.position = position
        kind = action.kind
        origin = action.origin
        needsApproval = action.needsApproval
        approvedAt = action.approvedAt
        (state, failureReason) = Self.state(action.state)
        notBefore = action.notBefore
        attempts = action.attempts
        createdAt = action.createdAt
        modifiedAt = action.modifiedAt
    }

    var model: OutboxAction {
        let actionState: OutboxAction.State = switch state {
        case "running": .running
        case "done": .done
        case "failed": .failed(reason: failureReason ?? "")
        default: .queued
        }
        return OutboxAction(id: id, accountID: accountID, kind: kind, origin: origin, needsApproval: needsApproval,
                            approvedAt: approvedAt, state: actionState, createdAt: createdAt, modifiedAt: modifiedAt,
                            notBefore: notBefore, attempts: attempts)
    }
}

/// Task 2.4: a draft. Address lists, attachments and references are JSON.
struct DraftRecord: Codable, FetchableRecord, PersistableRecord {
    static let databaseTableName = "draft"
    var id: UUID
    var accountID: UUID
    var messageIDHeader: String
    var to: [EmailAddress]
    var cc: [EmailAddress]
    var bcc: [EmailAddress]
    var subject: String
    var html: String
    var plainText: String
    var attachments: [DraftAttachment]
    var inReplyTo: String?
    var references: [String]
    var modifiedAt: Date

    enum CodingKeys: String, CodingKey {
        case id, subject, html, attachments, references
        case accountID = "account_id", messageIDHeader = "message_id_header", to = "to_addresses", cc = "cc_addresses"
        case bcc = "bcc_addresses", plainText = "plain_text", inReplyTo = "in_reply_to", modifiedAt = "modified_at"
    }

    init(_ draft: Draft) {
        id = draft.id
        accountID = draft.accountID
        messageIDHeader = draft.messageIDHeader
        to = draft.to
        cc = draft.cc
        bcc = draft.bcc
        subject = draft.subject
        html = draft.html
        plainText = draft.plainText
        attachments = draft.attachments
        inReplyTo = draft.inReplyTo
        references = draft.references
        modifiedAt = draft.modifiedAt
    }

    var model: Draft {
        Draft(id: id, accountID: accountID, messageIDHeader: messageIDHeader, to: to, cc: cc, bcc: bcc, subject: subject,
              html: html, plainText: plainText, attachments: attachments, inReplyTo: inReplyTo, references: references,
              modifiedAt: modifiedAt)
    }
}

/// Summaries, S5: one kept summary. `message_ids` and `language` are JSON: a language's own
/// coding keeps the parts it was made with, so it reads back equal (an identifier string would
/// come back with an inferred script, "de-Latn" for "de").
struct ThreadSummaryRecord: Codable, FetchableRecord, PersistableRecord {
    static let databaseTableName = "thread_summary"
    var id: UUID
    var threadID: UUID
    var messageIDs: [UUID]
    var whereItStands: String?
    var decided: String?
    var askedOfYou: String?
    var language: Locale.Language
    var isHidden: Bool
    var madeAt: Date

    enum CodingKeys: String, CodingKey {
        case id, decided, language
        case threadID = "thread_id", messageIDs = "message_ids", whereItStands = "where_it_stands"
        case askedOfYou = "asked_of_you", isHidden = "is_hidden", madeAt = "made_at"
    }

    init(_ summary: ThreadSummary) {
        id = summary.id
        threadID = summary.threadID
        messageIDs = summary.messageIDs
        whereItStands = summary.parts.whereItStands
        decided = summary.parts.decided
        askedOfYou = summary.parts.askedOfYou
        language = summary.language
        isHidden = summary.isHidden
        madeAt = summary.madeAt
    }

    var model: ThreadSummary {
        ThreadSummary(
            id: id, threadID: threadID, messageIDs: messageIDs,
            parts: SummaryParts(whereItStands: whereItStands, decided: decided, askedOfYou: askedOfYou),
            language: language, isHidden: isHidden, madeAt: madeAt)
    }
}
