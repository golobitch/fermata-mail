import Foundation
import GRDB

/// Everything the Mail screen draws, read in one transaction.
public struct MailSnapshot: Sendable, Equatable {
    public var accounts: [Account]
    public var mailboxes: [Mailbox]
    public var threads: [MailThread]
    /// Newest first.
    public var messages: [Message]
    /// Messages whose body is downloaded. The bodies themselves stay in the database and are
    /// read one at a time with `body(of:)`: all of them would be hundreds of MB per snapshot.
    public var bodiedMessageIDs: Set<Message.ID>
    public var attachments: [Attachment]
    public var snoozes: [Snooze]
    /// Outbox actions that failed for good, until the person dismisses them (task 2.2).
    public var failedActions: [OutboxAction]
    /// Lower-cased addresses whose remote images load (task 2.7).
    public var remoteContentSenders: Set<String>
    /// Lower-cased addresses whose mail always opens in its original colours (dark mode, DM6).
    public var originalColoursSenders: Set<String>
    /// Sends still queued after `stalledAfterAttempts` failed tries (final review I3).
    public var stalledSends: [OutboxAction]
    public static let stalledAfterAttempts = 3
    /// Send delay: every send not yet done or failed, the person's own or approved, with its
    /// draft, in the order they fall due, then queue order.
    public var waitingSends: [WaitingSendRecord]

    public init(
        accounts: [Account], mailboxes: [Mailbox], threads: [MailThread], messages: [Message],
        bodiedMessageIDs: Set<Message.ID>, attachments: [Attachment], snoozes: [Snooze], failedActions: [OutboxAction] = [],
        remoteContentSenders: Set<String> = [], originalColoursSenders: Set<String> = [], stalledSends: [OutboxAction] = [],
        waitingSends: [WaitingSendRecord] = []
    ) {
        self.accounts = accounts
        self.mailboxes = mailboxes
        self.threads = threads
        self.messages = messages
        self.bodiedMessageIDs = bodiedMessageIDs
        self.attachments = attachments
        self.snoozes = snoozes
        self.failedActions = failedActions
        self.remoteContentSenders = remoteContentSenders
        self.originalColoursSenders = originalColoursSenders
        self.stalledSends = stalledSends
        self.waitingSends = waitingSends
    }
}

/// A send queued or running, with its draft: `nil` when the draft is gone, which fails the send.
public struct WaitingSendRecord: Sendable, Equatable {
    public let action: OutboxAction
    public let draft: Draft?

    public init(action: OutboxAction, draft: Draft?) {
        self.action = action
        self.draft = draft
    }
}

/// One message whose body is still to be downloaded, with a remote UID to fetch it by.
public struct BodyRequest: Sendable, Hashable {
    public var messageID: Message.ID
    public var remoteUID: String

    public init(messageID: Message.ID, remoteUID: String) {
        self.messageID = messageID
        self.remoteUID = remoteUID
    }
}

/// Where a mailbox's sync stands.
public struct SyncPosition: Sendable, Equatable {
    /// `nil` before the first batch, or after a full pass began.
    public var cursor: String?
    /// Set while a full pass is in progress: the generation its memberships carry.
    public var fullPassGeneration: Int?

    public init(cursor: String?, fullPassGeneration: Int?) {
        self.cursor = cursor
        self.fullPassGeneration = fullPassGeneration
    }
}

/// Reads and writes mail in the local store. Each write is one transaction.
public struct MailStore: Sendable {
    let database: AppDatabase

    public init(_ database: AppDatabase) {
        self.database = database
    }

    var writer: any DatabaseWriter { database.writer }

    // MARK: Accounts

    public func accounts() throws -> [Account] {
        try writer.read { db in try AccountRecord.order(sql: "rowid").fetchAll(db).map(\.model) }
    }

    public func accountID(ofMailbox mailbox: Mailbox.ID) throws -> Account.ID? {
        try writer.read { db in try MailboxRecord.fetchOne(db, key: mailbox)?.accountID }
    }

    public func accountID(ofMessage message: Message.ID) throws -> Account.ID? {
        try writer.read { db in try MessageRecord.fetchOne(db, key: message)?.accountID }
    }

    public func save(_ account: Account) throws {
        try writer.write { db in try AccountRecord(account).upsert(db) }
    }

    /// Removes the account and everything it owns, snoozes included.
    public func deleteAccount(_ id: Account.ID) throws {
        _ = try writer.write { db in try AccountRecord.deleteOne(db, key: id) }
    }

    /// Sets the account's sync status; `syncedAt` also records when a pass last finished cleanly.
    public func setSyncStatus(_ status: Account.SyncStatus, for id: Account.ID, syncedAt: Date? = nil) throws {
        try writer.write { db in
            guard var record = try AccountRecord.fetchOne(db, key: id) else { return }
            record.syncStatus = status
            if let syncedAt { record.lastSyncedAt = syncedAt }
            try record.update(db)
        }
    }

    /// The name on mail sent from the account. Spaces at either end go; a blank name clears it.
    public func setSenderName(_ name: String?, for id: Account.ID) throws {
        try writer.write { db in
            guard var record = try AccountRecord.fetchOne(db, key: id) else { return }
            let trimmed = name?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            record.senderName = trimmed.isEmpty ? nil : trimmed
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

    /// Writes one batch for one mailbox and its cursor, in one transaction (RF1-1):
    /// - a removed UID leaves its mailbox first, so a copy that replaces it in the same batch
    ///   finds its message (phase 3 final review C1);
    /// - a copy already known by its remote UID is updated in place;
    /// - otherwise a message the account already holds under the same Message-ID gains this
    ///   mailbox (a copy elsewhere, a move, a copy that replaces one removed here, or the same
    ///   message after a UIDVALIDITY change);
    /// - otherwise it is new, and joins a thread by its headers;
    /// - at the end of a full pass every membership the pass didn't see leaves its mailbox.
    ///   A message left in no mailbox stays until `removeOrphanedMessages`, so a move seen in
    ///   two mailboxes keeps its row.
    public func apply(_ changes: MailboxChanges) throws {
        try writer.write { db in
            var touched = Set<UUID>()
            var replaced = Set<UUID>()
            for uid in changes.removedRemoteUIDs {
                let copy = MessageMailboxRecord.filter(Column("mailbox_id") == changes.mailboxID && Column("remote_uid") == uid)
                if let membership = try copy.fetchOne(db) { replaced.insert(membership.messageID) }
                try copy.deleteAll(db)
            }
            for incoming in changes.upserted {
                try upsert(incoming, changes, replaced: replaced, db, &touched)
            }
            for change in changes.flagChanges {
                try db.execute(sql: """
                    UPDATE message SET is_read = ?, is_flagged = ?
                    WHERE id = (SELECT message_id FROM message_mailbox WHERE mailbox_id = ? AND remote_uid = ?)
                    """, arguments: [change.isRead, change.isFlagged, changes.mailboxID, change.remoteUID])
            }
            if changes.finishesResync, let generation = changes.resyncGeneration {
                try MessageMailboxRecord
                    .filter(Column("mailbox_id") == changes.mailboxID)
                    .filter(Column("resync_generation") == nil || Column("resync_generation") < generation)
                    .deleteAll(db)
                try db.execute(
                    sql: "UPDATE sync_state SET in_full_pass = 0 WHERE account_id = ? AND mailbox_id = ?",
                    arguments: [changes.accountID, changes.mailboxID])
            }
            try saveCursor(changes.cursor, account: changes.accountID, mailbox: changes.mailboxID, db)
            for thread in touched {
                try Threading.refresh(thread, db)
            }
        }
    }

    /// `replaced`: messages whose copy in this mailbox this batch removed.
    private func upsert(
        _ incoming: IncomingMessage, _ changes: MailboxChanges, replaced: Set<UUID>, _ db: Database, _ touched: inout Set<UUID>
    ) throws {
        let sameCopy = MessageMailboxRecord.filter(Column("mailbox_id") == changes.mailboxID && Column("remote_uid") == incoming.remoteUID)
        if var membership = try sameCopy.fetchOne(db) {
            try updateFlags(of: membership.messageID, from: incoming, db)
            if let generation = changes.resyncGeneration {
                membership.resyncGeneration = generation
                try membership.update(db)
            }
            return
        }
        if let header = incoming.messageIDHeader, let existing = try sameMessage(header, as: changes, db) {
            // The row takes the headers of a copy that replaces its copy here (a draft saved
            // again, or a sent Gmail draft in All Mail: phase 3 final review C1), or, when it is
            // known only from Drafts, of a copy found anywhere else (the sent message: final
            // review I4). Its old body goes, to be fetched again; the row and its ID stay.
            if try replaced.contains(existing) || (isOnlyInDrafts(existing, db) && !isDrafts(changes.mailboxID, db)),
                let current = try MessageRecord.fetchOne(db, key: existing)
            {
                try MessageRecord(id: existing, accountID: current.accountID, threadID: current.threadID, incoming: incoming).update(db)
                try MessageBodyRecord.filter(Column("message_id") == existing).deleteAll(db)
                try AttachmentRecord.filter(Column("message_id") == existing).deleteAll(db)
                touched.insert(current.threadID)
            }
            try MessageMailboxRecord(
                messageID: existing, mailboxID: changes.mailboxID, remoteUID: incoming.remoteUID,
                resyncGeneration: changes.resyncGeneration
            ).upsert(db)
            try updateFlags(of: existing, from: incoming, db)
            return
        }
        let thread = try Threading.thread(for: incoming, account: changes.accountID, db)
        let message = MessageRecord(id: UUID(), accountID: changes.accountID, threadID: thread, incoming: incoming)
        try message.insert(db)
        try MessageMailboxRecord(
            messageID: message.id, mailboxID: changes.mailboxID, remoteUID: incoming.remoteUID,
            resyncGeneration: changes.resyncGeneration
        ).insert(db)
        for header in Threading.referenceHeaders(of: incoming) {
            try MessageReferenceRecord(messageID: message.id, header: header).insert(db)
        }
        touched.insert(thread)
    }

    private func isDrafts(_ mailbox: Mailbox.ID, _ db: Database) throws -> Bool {
        try String.fetchOne(db, sql: "SELECT role FROM mailbox WHERE id = ?", arguments: [mailbox]) == Mailbox.Role.drafts.rawValue
    }

    /// Whether every copy of the message sits in a Drafts mailbox.
    private func isOnlyInDrafts(_ message: Message.ID, _ db: Database) throws -> Bool {
        try Bool.fetchOne(db, sql: """
            SELECT COUNT(*) > 0 AND SUM(CASE WHEN mailbox.role = ? THEN 0 ELSE 1 END) = 0
            FROM message_mailbox JOIN mailbox ON mailbox.id = message_mailbox.mailbox_id
            WHERE message_mailbox.message_id = ?
            """, arguments: [Mailbox.Role.drafts.rawValue, message]) ?? false
    }

    /// The message an incoming copy with this Message-ID belongs to: one with no copy in this
    /// mailbox (a move, a copy elsewhere, or one whose copy here the batch removed), or, during
    /// a full pass, one whose copy here is from an older pass (the same copy under a new UID).
    /// A message whose copy here is current is a different message that shares the header,
    /// such as a list post that also reached you directly, so it gets a row of its own.
    private func sameMessage(_ header: String, as changes: MailboxChanges, _ db: Database) throws -> UUID? {
        try UUID.fetchOne(db, sql: """
            SELECT message.id FROM message
            LEFT JOIN message_mailbox ON message_mailbox.message_id = message.id AND message_mailbox.mailbox_id = ?
            WHERE message.account_id = ? AND message.message_id_header = ?
              AND (message_mailbox.message_id IS NULL
                   OR (? IS NOT NULL AND (message_mailbox.resync_generation IS NULL OR message_mailbox.resync_generation < ?)))
            ORDER BY message_mailbox.message_id IS NULL, message.rowid
            LIMIT 1
            """, arguments: [changes.mailboxID, changes.accountID, header, changes.resyncGeneration, changes.resyncGeneration])
    }

    private func updateFlags(of message: UUID, from incoming: IncomingMessage, _ db: Database) throws {
        try MessageRecord.filter(key: message).updateAll(
            db, Column("is_read").set(to: incoming.isRead), Column("is_flagged").set(to: incoming.isFlagged))
    }

    /// Deletes the account's messages that no mailbox holds any more, with their bodies,
    /// attachments and search entries, and any thread left empty. Snoozes stay: they name
    /// messages by Message-ID and reattach if the message returns. Run after a full header pass.
    public func removeOrphanedMessages(account: Account.ID) throws {
        try writer.write { db in
            let orphans = try MessageRecord
                .filter(Column("account_id") == account)
                .filter(sql: "NOT EXISTS (SELECT 1 FROM message_mailbox WHERE message_id = message.id)")
                .fetchAll(db)
            for orphan in orphans {
                try orphan.delete(db)
            }
            for thread in Set(orphans.map(\.threadID)) {
                try Threading.refresh(thread, db)
            }
        }
    }

    // MARK: Bodies to download

    /// Messages of the account with no body yet, newest first, each with one remote UID to
    /// fetch it by.
    public func bodyQueue(account: Account.ID, limit: Int) throws -> [BodyRequest] {
        try writer.read { db in
            try Row.fetchAll(db, sql: """
                SELECT message.id, message_mailbox.remote_uid FROM message
                JOIN message_mailbox ON message_mailbox.message_id = message.id
                WHERE message.account_id = ? AND NOT EXISTS (SELECT 1 FROM message_body WHERE message_body.message_id = message.id)
                GROUP BY message.id ORDER BY message.date DESC LIMIT ?
                """, arguments: [account, limit]
            ).map { BodyRequest(messageID: $0[0], remoteUID: $0[1]) }
        }
    }

    /// The request for one message, or `nil` when it has a body already or no mailbox.
    public func bodyRequest(for message: Message.ID) throws -> BodyRequest? {
        try writer.read { db in
            try Row.fetchOne(db, sql: """
                SELECT message.id, message_mailbox.remote_uid FROM message
                JOIN message_mailbox ON message_mailbox.message_id = message.id
                WHERE message.id = ? AND NOT EXISTS (SELECT 1 FROM message_body WHERE message_body.message_id = message.id)
                LIMIT 1
                """, arguments: [message]
            ).map { BodyRequest(messageID: $0[0], remoteUID: $0[1]) }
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

    /// Where the mailbox's sync stands: its cursor (`nil` before the first batch of a full pass)
    /// and, during a full pass, that pass's generation.
    public func syncPosition(account: Account.ID, mailbox: Mailbox.ID) throws -> SyncPosition {
        try writer.read { db in
            guard let row = try Row.fetchOne(
                db, sql: "SELECT cursor, resync_generation, in_full_pass FROM sync_state WHERE account_id = ? AND mailbox_id = ?",
                arguments: [account, mailbox])
            else { return SyncPosition(cursor: nil, fullPassGeneration: nil) }
            let cursor: String = row["cursor"]
            let inFullPass: Bool = row["in_full_pass"]
            return SyncPosition(cursor: cursor.isEmpty ? nil : cursor, fullPassGeneration: inFullPass ? row["resync_generation"] : nil)
        }
    }

    /// Starts a full pass over the mailbox (a first sync, a UIDVALIDITY change, or "Resync This
    /// Mailbox"): drops the cursor and returns the pass's new generation.
    @discardableResult
    public func beginFullPass(account: Account.ID, mailbox: Mailbox.ID) throws -> Int {
        try writer.write { db in
            if var state = try SyncStateRecord.filter(Column("account_id") == account && Column("mailbox_id") == mailbox).fetchOne(db) {
                state.cursor = ""
                state.resyncGeneration += 1
                state.updatedAt = Date()
                try state.update(db)
                try db.execute(sql: "UPDATE sync_state SET in_full_pass = 1 WHERE id = ?", arguments: [state.id])
                return state.resyncGeneration
            }
            let state = SyncStateRecord(
                id: UUID(), accountID: account, mailboxID: mailbox, calendarID: nil, cursor: "",
                resyncGeneration: 1, updatedAt: Date())
            try state.insert(db)
            try db.execute(sql: "UPDATE sync_state SET in_full_pass = 1 WHERE id = ?", arguments: [state.id])
            return 1
        }
    }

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

    /// The downloaded body of one message, or `nil` while there is none.
    public func body(of message: Message.ID) throws -> MessageBody? {
        try writer.read { db in try MessageBodyRecord.filter(Column("message_id") == message).fetchOne(db)?.model }
    }

    public func snapshot() throws -> MailSnapshot {
        try writer.read(Self.snapshot)
    }

    /// The snapshot now, then after each change: the newest only, at most one per 250 ms.
    public func snapshots() -> AsyncThrowingStream<MailSnapshot, any Error> {
        let observation = ValueObservation.tracking(Self.snapshot).removeDuplicates()
        let writer = self.writer
        // The newest only, here too: a busy main actor never queues whole snapshots.
        return AsyncThrowingStream(bufferingPolicy: .bufferingNewest(1)) { continuation in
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
        var messages = try MessageRecord.order(Column("date").desc).fetchAll(db).map { $0.model(mailboxIDs: mailboxIDs[$0.id] ?? []) }
        let mailboxes = try MailboxRecord.order(sql: "rowid").fetchAll(db).map(\.model)
        // Task 2.2: what the outbox is about to do shows now (plan call 1).
        OutboxOverlay.apply(try OutboxOverlay.pending(db), to: &messages, mailboxes: mailboxes)
        var unread: [UUID: Int] = [:]
        for message in messages where !message.isRead {
            for mailbox in message.mailboxIDs { unread[mailbox, default: 0] += 1 }
        }
        return MailSnapshot(
            accounts: try AccountRecord.order(sql: "rowid").fetchAll(db).map(\.model),
            mailboxes: mailboxes.map {
                var mailbox = $0
                mailbox.unreadCount = unread[mailbox.id] ?? 0
                return mailbox
            },
            threads: try ThreadRecord.order(Column("last_message_at").desc).fetchAll(db).map(\.model),
            messages: messages,
            bodiedMessageIDs: Set(try UUID.fetchAll(db, sql: "SELECT message_id FROM message_body")),
            attachments: try AttachmentRecord.order(sql: "rowid").fetchAll(db).map(\.model),
            snoozes: try SnoozeRecord.order(sql: "rowid").fetchAll(db).map(\.model),
            failedActions: try OutboxRecord.filter(Column("state") == "failed").order(Column("position")).fetchAll(db).map(\.model),
            remoteContentSenders: Set(try String.fetchAll(db, sql: "SELECT address FROM remote_content_sender")),
            originalColoursSenders: Set(try String.fetchAll(db, sql: "SELECT address FROM original_colours_sender WHERE original")),
            stalledSends: try OutboxRecord
                .filter(Column("state") == "queued" && Column("attempts") >= MailSnapshot.stalledAfterAttempts)
                .order(Column("position")).fetchAll(db).map(\.model)
                .filter { if case .send = $0.kind { true } else { false } },
            waitingSends: try waitingSends(db))
    }

    private static func waitingSends(_ db: Database) throws -> [WaitingSendRecord] {
        // A send with no time is due at once: SQLite puts NULL first.
        try OutboxRecord
            .filter(Column("state") == "queued" || Column("state") == "running")
            .filter(Column("needs_approval") == false || Column("approved_at") != nil)
            .order(Column("not_before"), Column("position"))
            .fetchAll(db)
            .compactMap { record in
                guard case .send(let draftID) = record.kind else { return nil }
                return WaitingSendRecord(action: record.model, draft: try DraftRecord.fetchOne(db, key: draftID)?.model)
            }
    }
}
