import Foundation
import GRDB

/// Everything the Mail screen draws, read in one transaction.
public struct MailSnapshot: Sendable, Equatable {
    public var accounts: [Account]
    public var mailboxes: [Mailbox]
    public var threads: [MailThread]
    /// Newest first.
    public var messages: [Message]
    /// Only bodies already downloaded.
    public var bodies: [MessageBody]
    public var attachments: [Attachment]
    public var snoozes: [Snooze]
}

/// Reads and writes mail in the local store. Each write is one transaction.
public struct MailStore: Sendable {
    let database: AppDatabase

    public init(_ database: AppDatabase) {
        self.database = database
    }

    private var writer: any DatabaseWriter { database.writer }

    // MARK: Accounts

    public func save(_ account: Account) throws {
        try writer.write { db in try AccountRecord(account).upsert(db) }
    }

    /// Removes the account and everything it owns, snoozes included.
    public func deleteAccount(_ id: Account.ID) throws {
        _ = try writer.write { db in try AccountRecord.deleteOne(db, key: id) }
    }

    public func setSyncStatus(_ status: Account.SyncStatus, for id: Account.ID) throws {
        try writer.write { db in
            guard var record = try AccountRecord.fetchOne(db, key: id) else { return }
            record.syncStatus = status
            try record.update(db)
        }
    }

    // MARK: Mailboxes

    /// Replaces the account's mailbox list. A mailbox already stored under the same provider ID
    /// keeps its UUID; one no longer listed is removed with its memberships.
    @discardableResult
    public func saveMailboxes(_ mailboxes: [Mailbox], for account: Account.ID) throws -> [Mailbox] {
        try writer.write { db in
            let existing = try MailboxRecord.filter(Column("account_id") == account).fetchAll(db)
            let byProvider = Dictionary(existing.map { ($0.providerID, $0) }, uniquingKeysWith: { first, _ in first })
            var saved: [Mailbox] = []
            for mailbox in mailboxes {
                var record = MailboxRecord(mailbox)
                record.accountID = account
                if let current = byProvider[mailbox.providerID] { record.id = current.id }
                try record.upsert(db)
                saved.append(record.model)
            }
            let listed = Set(mailboxes.map(\.providerID))
            for record in existing where !listed.contains(record.providerID) {
                try record.delete(db)
            }
            return saved
        }
    }

    // MARK: Messages

    /// Writes one batch for one mailbox and its cursor, in one transaction (RF1-1). Task 1.6
    /// adds matching by Message-ID, removals, resync generations and threading by headers;
    /// for now each new message gets a thread of its own.
    public func apply(_ changes: MailboxChanges) throws {
        try writer.write { db in
            for incoming in changes.upserted {
                let thread = ThreadRecord(
                    id: UUID(), accountID: changes.accountID, providerID: incoming.providerThreadID,
                    subject: incoming.subject, lastMessageAt: incoming.date)
                try thread.insert(db)
                let message = MessageRecord(id: UUID(), accountID: changes.accountID, threadID: thread.id, incoming: incoming)
                try message.insert(db)
                try MessageMailboxRecord(
                    messageID: message.id, mailboxID: changes.mailboxID, remoteUID: incoming.remoteUID,
                    resyncGeneration: changes.resyncGeneration
                ).insert(db)
                for header in incoming.references {
                    try MessageReferenceRecord(messageID: message.id, header: header).insert(db)
                }
            }
            try saveCursor(changes.cursor, account: changes.accountID, mailbox: changes.mailboxID, db)
        }
    }

    /// Stores a downloaded body, replacing any earlier one and its attachments. A snippet, when
    /// given, replaces the message's.
    public func saveBody(_ body: MessageBody, attachments: [Attachment] = [], snippet: String? = nil) throws {
        try writer.write { db in
            try MessageBodyRecord.filter(Column("message_id") == body.messageID).deleteAll(db)
            try MessageBodyRecord(body).insert(db)
            try AttachmentRecord.filter(Column("message_id") == body.messageID).deleteAll(db)
            for attachment in attachments {
                try AttachmentRecord(attachment).insert(db)
            }
            if let snippet {
                try MessageRecord.filter(key: body.messageID).updateAll(db, Column("snippet").set(to: snippet))
            }
        }
    }

    // MARK: Fermata-only state

    /// One snooze per message: a new one for the same account and Message-ID replaces the old.
    public func save(_ snooze: Snooze) throws {
        try writer.write { db in
            try SnoozeRecord
                .filter(Column("account_id") == snooze.accountID && Column("message_id_header") == snooze.messageIDHeader)
                .filter(Column("id") != snooze.id)
                .deleteAll(db)
            try SnoozeRecord(snooze).upsert(db)
        }
    }

    // MARK: Sync state

    public func syncState(account: Account.ID, mailbox: Mailbox.ID) throws -> SyncState? {
        try writer.read { db in
            try SyncStateRecord
                .filter(Column("account_id") == account && Column("mailbox_id") == mailbox)
                .fetchOne(db)?.model
        }
    }

    private func saveCursor(_ cursor: String, account: Account.ID, mailbox: Mailbox.ID, _ db: Database) throws {
        if var state = try SyncStateRecord.filter(Column("account_id") == account && Column("mailbox_id") == mailbox).fetchOne(db) {
            state.cursor = cursor
            state.updatedAt = Date()
            try state.update(db)
        } else {
            try SyncStateRecord(
                id: UUID(), accountID: account, mailboxID: mailbox, calendarID: nil, cursor: cursor,
                resyncGeneration: 0, updatedAt: Date()
            ).insert(db)
        }
    }

    // MARK: Search

    /// Messages matching `text` in subject, sender or body, best match first, then newest.
    /// Works offline; finds body words only in bodies already downloaded.
    public func search(_ text: String, limit: Int = 200) throws -> [Message.ID] {
        guard let pattern = SearchIndex.matchExpression(for: text) else { return [] }
        return try writer.read { db in
            try UUID.fetchAll(db, sql: """
                SELECT message.id FROM message_search JOIN message ON message.rowid = message_search.rowid
                WHERE message_search MATCH ? ORDER BY bm25(message_search), message.date DESC LIMIT ?
                """, arguments: [pattern, limit])
        }
    }

    // MARK: Reading

    public func snapshot() throws -> MailSnapshot {
        try writer.read(Self.snapshot)
    }

    /// The snapshot now, then after each change: the newest only, at most one per 250 ms.
    public func snapshots() -> AsyncThrowingStream<MailSnapshot, any Error> {
        let observation = ValueObservation.tracking(Self.snapshot).removeDuplicates()
        let writer = self.writer
        return AsyncThrowingStream { continuation in
            let task = Task {
                do {
                    for try await snapshot in observation.values(in: writer, bufferingPolicy: .bufferingNewest(1)) {
                        continuation.yield(snapshot)
                        try await Task.sleep(for: .milliseconds(250))
                    }
                    continuation.finish()
                } catch is CancellationError {
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    private static func snapshot(_ db: Database) throws -> MailSnapshot {
        let memberships = try MessageMailboxRecord.fetchAll(db)
        var mailboxIDs: [UUID: [UUID]] = [:]
        for membership in memberships {
            mailboxIDs[membership.messageID, default: []].append(membership.mailboxID)
        }
        return MailSnapshot(
            accounts: try AccountRecord.order(sql: "rowid").fetchAll(db).map(\.model),
            mailboxes: try MailboxRecord.order(sql: "rowid").fetchAll(db).map(\.model),
            threads: try ThreadRecord.order(Column("last_message_at").desc).fetchAll(db).map(\.model),
            messages: try MessageRecord.order(Column("date").desc).fetchAll(db).map { $0.model(mailboxIDs: mailboxIDs[$0.id] ?? []) },
            bodies: try MessageBodyRecord.order(sql: "rowid").fetchAll(db).map(\.model),
            attachments: try AttachmentRecord.order(sql: "rowid").fetchAll(db).map(\.model),
            snoozes: try SnoozeRecord.order(sql: "rowid").fetchAll(db).map(\.model))
    }
}
