import Foundation
import GRDB

/// One thread as a summary reads it (spec section 15, "What the model is given"): its messages,
/// the stored text of those that have it, its account's mailboxes and the reader.
public struct SummaryMaterial: Sendable, Equatable {
    public let thread: MailThread
    public let messages: [Message]
    public let bodies: [Message.ID: MessageBody]
    public let mailboxes: [Mailbox]
    /// The account's own address, under the name it sends with.
    public let reader: EmailAddress

    public init(thread: MailThread, messages: [Message], bodies: [Message.ID: MessageBody], mailboxes: [Mailbox], reader: EmailAddress) {
        self.thread = thread
        self.messages = messages
        self.bodies = bodies
        self.mailboxes = mailboxes
        self.reader = reader
    }

    /// The text the model is given, prepared.
    public var text: SummaryText {
        SummaryText.make(thread: messages, bodies: bodies, mailboxes: mailboxes, reader: reader)
    }
}

/// A thread's kept summary (spec section 15, "Keeping a summary"): derived data, kept until the
/// thread changes under it, never synced.
public struct ThreadSummary: Sendable, Equatable {
    public let id: UUID
    public let threadID: MailThread.ID
    /// The messages the summary read, sorted.
    public let messageIDs: [Message.ID]
    public var parts: SummaryParts
    /// What it is written in.
    public let language: Locale.Language
    /// "Hide summary" (plan Q5): kept with the summary, so it survives a relaunch.
    public var isHidden: Bool
    public let madeAt: Date

    public init(
        id: UUID, threadID: MailThread.ID, messageIDs: [Message.ID], parts: SummaryParts, language: Locale.Language,
        isHidden: Bool, madeAt: Date
    ) {
        self.id = id
        self.threadID = threadID
        self.messageIDs = messageIDs.sorted()
        self.parts = parts
        self.language = language
        self.isHidden = isHidden
        self.madeAt = madeAt
    }
}

/// What a thread's prepared text depends on, short of the text itself (final review I4): its
/// messages, the mailboxes each is in and the stored text each has. Read without the text, so it
/// is cheap enough to read whenever the card is drawn.
public struct SummaryReadingKey: Hashable, Sendable {
    let rows: [String]
}

/// What summaries read from the store, and the kept summaries. The proof reads a store opened
/// with `AppDatabase.openReadOnly(at:)` and never keeps a summary; holding the database keeps
/// that copy for as long as this reads it.
public struct SummaryStore: Sendable {
    let database: AppDatabase

    public init(_ database: AppDatabase) {
        self.database = database
    }

    /// Every thread, newest first.
    public func threads() throws -> [MailThread] {
        try database.writer.read { db in
            try ThreadRecord.order(Column("last_message_at").desc, Column("id")).fetchAll(db).map(\.model)
        }
    }

    /// The thread a message belongs to, or `nil` when no message has that ID.
    public func thread(ofMessage message: Message.ID) throws -> MailThread.ID? {
        try database.writer.read { db in
            try UUID.fetchOne(db, sql: "SELECT thread_id FROM message WHERE id = ?", arguments: [message])
        }
    }

    /// One thread's material, or `nil` when no thread has that ID.
    public func material(of id: MailThread.ID) throws -> SummaryMaterial? {
        try database.writer.read { db in
            guard let thread = try ThreadRecord.fetchOne(db, key: id) else { return nil }
            let messages = try Self.messages(of: id, db)
            let bodies = try MessageBodyRecord.filter(messages.map(\.id).contains(Column("message_id"))).fetchAll(db)
            let account = try AccountRecord.fetchOne(db, key: thread.accountID)
            let reader = EmailAddress(name: account?.senderName, address: account?.address ?? "")
            return SummaryMaterial(
                thread: thread.model,
                messages: messages,
                bodies: Dictionary(bodies.map { ($0.messageID, $0.model) }, uniquingKeysWith: { first, _ in first }),
                mailboxes: try Self.mailboxes(of: thread.accountID, db),
                reader: reader)
        }
    }

    /// What the thread's prepared text depends on, or `nil` when no thread has that ID.
    public func readingKey(of id: MailThread.ID) throws -> SummaryReadingKey? {
        try database.writer.read { db in
            guard try ThreadRecord.exists(db, key: id) else { return nil }
            let rows = try Row.fetchAll(db, sql: """
                SELECT hex(message.id), hex(message_mailbox.mailbox_id), hex(message_body.id)
                FROM message
                LEFT JOIN message_mailbox ON message_mailbox.message_id = message.id
                LEFT JOIN message_body ON message_body.message_id = message.id
                WHERE message.thread_id = ?
                ORDER BY 1, 2, 3
                """, arguments: [id])
            return SummaryReadingKey(rows: rows.map { row in
                [row[0] as String, row[1] as String? ?? "-", row[2] as String? ?? "-"].joined(separator: " ")
            })
        }
    }

    /// The thread's messages, each with the mailboxes it is in.
    private static func messages(of thread: MailThread.ID, _ db: Database) throws -> [Message] {
        let records = try MessageRecord.filter(Column("thread_id") == thread).fetchAll(db)
        var mailboxIDs: [UUID: [UUID]] = [:]
        for membership in try MessageMailboxRecord.filter(records.map(\.id).contains(Column("message_id"))).fetchAll(db) {
            mailboxIDs[membership.messageID, default: []].append(membership.mailboxID)
        }
        return records.map { $0.model(mailboxIDs: mailboxIDs[$0.id] ?? []) }
    }

    private static func mailboxes(of account: Account.ID, _ db: Database) throws -> [Mailbox] {
        try MailboxRecord.filter(Column("account_id") == account).order(sql: "rowid").fetchAll(db).map(\.model)
    }

    // MARK: Kept summaries

    /// The thread's kept summary, or `nil` when it has none.
    public func summary(of thread: MailThread.ID) throws -> ThreadSummary? {
        try database.writer.read { db in
            try ThreadSummaryRecord.filter(Column("thread_id") == thread).fetchOne(db)?.model
        }
    }

    /// Keeps the summary as its thread's, replacing any kept before, but only if the messages a
    /// summary reads (`SummaryText.reads`) are still `startedFrom`, the ones it read when it was
    /// started. Checked in the same transaction as the write, so a message that arrives mid-run
    /// is never missed (RF-S-3); a draft saved meanwhile changes nothing it read (final review
    /// I2). Returns whether it kept it.
    public func keep(_ summary: ThreadSummary, startedFrom: Set<Message.ID>) throws -> Bool {
        try database.writer.write { db in
            guard let thread = try ThreadRecord.fetchOne(db, key: summary.threadID) else { return false }
            let now = SummaryText.reads(try Self.messages(of: thread.id, db), mailboxes: try Self.mailboxes(of: thread.accountID, db))
            guard now == startedFrom else { return false }
            try ThreadSummaryRecord.filter(Column("thread_id") == summary.threadID).deleteAll(db)
            try ThreadSummaryRecord(summary).insert(db)
            return true
        }
    }

    /// Hides or shows the thread's kept summary; nothing when it has none.
    public func setHidden(_ hidden: Bool, for thread: MailThread.ID) throws {
        try database.writer.write { db in
            try ThreadSummaryRecord.filter(Column("thread_id") == thread).updateAll(db, Column("is_hidden").set(to: hidden))
        }
    }
}
