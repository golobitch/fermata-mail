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

/// What summaries read from the store. Works on a store opened with
/// `AppDatabase.openReadOnly(at:)`, which the proof uses: nothing here writes, and holding the
/// database keeps that copy for as long as this reads it.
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

    /// One thread's material, or `nil` when no thread has that ID.
    public func material(of id: MailThread.ID) throws -> SummaryMaterial? {
        try database.writer.read { db in
            guard let thread = try ThreadRecord.fetchOne(db, key: id) else { return nil }
            let records = try MessageRecord.filter(Column("thread_id") == id).fetchAll(db)
            let ids = records.map(\.id)
            var mailboxIDs: [UUID: [UUID]] = [:]
            for membership in try MessageMailboxRecord.filter(ids.contains(Column("message_id"))).fetchAll(db) {
                mailboxIDs[membership.messageID, default: []].append(membership.mailboxID)
            }
            let bodies = try MessageBodyRecord.filter(ids.contains(Column("message_id"))).fetchAll(db)
            let account = try AccountRecord.fetchOne(db, key: thread.accountID)
            let reader = EmailAddress(name: account?.senderName, address: account?.address ?? "")
            return SummaryMaterial(
                thread: thread.model,
                messages: records.map { $0.model(mailboxIDs: mailboxIDs[$0.id] ?? []) },
                bodies: Dictionary(bodies.map { ($0.messageID, $0.model) }, uniquingKeysWith: { first, _ in first }),
                mailboxes: try MailboxRecord.filter(Column("account_id") == thread.accountID).order(sql: "rowid").fetchAll(db).map(\.model),
                reader: reader)
        }
    }
}
