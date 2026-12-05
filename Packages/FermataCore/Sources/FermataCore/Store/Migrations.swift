import GRDB

extension AppDatabase {
    /// Every schema change, in order. Never edit a shipped migration; add a new one.
    static var migrator: DatabaseMigrator {
        var migrator = DatabaseMigrator()
        migrator.registerMigration("v1", migrate: createMailTables)
        migrator.registerMigration("v1-search", migrate: createSearchIndex)
        migrator.registerMigration("v1-full-pass") { db in
            // Task 1.6: a full pass survives an interruption, so its generation is still applied on resume.
            try db.alter(table: "sync_state") { t in t.add(column: "in_full_pass", .boolean).notNull().defaults(to: false) }
        }
        migrator.registerMigration("v2-outbox", migrate: createOutbox)
        migrator.registerMigration("v2-draft") { db in
            // Task 2.4: what Compose edits; addresses, attachments and references are JSON.
            try db.create(table: "draft") { t in
                t.primaryKey("id", .blob)
                t.column("account_id", .blob).notNull().indexed().references("account", onDelete: .cascade)
                t.column("message_id_header", .text).notNull()
                t.column("to_addresses", .text).notNull()
                t.column("cc_addresses", .text).notNull()
                t.column("bcc_addresses", .text).notNull()
                t.column("subject", .text).notNull()
                t.column("html", .text).notNull()
                t.column("plain_text", .text).notNull()
                t.column("attachments", .text).notNull()
                t.column("in_reply_to", .text)
                t.column("references", .text).notNull()
                t.column("modified_at", .datetime).notNull()
            }
        }
        migrator.registerMigration("v2-remote-content") { db in
            // Task 2.7: senders whose remote images load; one row per lower-cased address.
            try db.create(table: "remote_content_sender") { t in
                t.primaryKey("id", .blob)
                t.column("address", .text).notNull().unique()
                t.column("modified_at", .datetime).notNull()
            }
        }
        migrator.registerMigration("v2-attachment-part") { db in
            // Task 2.8: where the provider keeps each attachment, for fetching it on first open.
            try db.alter(table: "attachment") { t in t.add(column: "part_ref", .text) }
        }
        migrator.registerMigration("v2-reply-to") { db in
            // Final review I7: where replies go; JSON addresses, empty when the message names none.
            try db.alter(table: "message") { t in t.add(column: "reply_to", .text) }
        }
        migrator.registerMigration("v2-sender-name") { db in
            // Owner's decision (2026-12-02): the name on mail sent from each account.
            try db.alter(table: "account") { t in t.add(column: "sender_name", .text) }
        }
        migrator.registerMigration("dark-original-colours") { db in
            // Dark mode, DM6: senders whose mail always opens in its original colours; one row per
            // lower-cased address. Undo sets `original` false rather than deleting (plan call 8).
            try db.create(table: "original_colours_sender") { t in
                t.primaryKey("id", .blob)
                t.column("address", .text).notNull().unique()
                t.column("original", .boolean).notNull()
                t.column("modified_at", .datetime).notNull()
            }
        }
        migrator.registerMigration("summary-cache", migrate: createSummaryCache)
        // Final review I2: a message joining the thread drops its summary only if the summary
        // would read it, which `thread_summary_message_joins` already checks as the message
        // takes its mailbox. A draft, or a message only in Trash or Junk, now leaves it.
        migrator.registerMigration("summary-cache-reads") { db in
            try db.execute(sql: "DROP TRIGGER thread_summary_message_insert")
        }
        return migrator
    }

    /// Summaries, S5 (spec section 15, "Keeping a summary"): one kept summary per thread.
    /// Derived from the mail, so not Fermata-only: no `modified_at`, and it never syncs.
    /// `message_ids` is JSON, the messages the summary read. Triggers drop the row when the
    /// thread changes under it:
    /// - a message joins the thread (removed by "summary-cache-reads": the last rule covers it);
    /// - a message the summary read is deleted, or moves to another thread (both threads change);
    /// - a message it didn't read takes a mailbox other than Drafts, Trash or Junk, so it would
    ///   now be read: a new message, a reply drafted in another app and then sent, or a message
    ///   taken out of Trash. Roles are written out, as a shipped migration never changes.
    private static func createSummaryCache(_ db: Database) throws {
        try db.create(table: "thread_summary") { t in
            t.primaryKey("id", .blob)
            t.column("thread_id", .blob).notNull().unique().references("thread", onDelete: .cascade)
            t.column("message_ids", .text).notNull()
            t.column("where_it_stands", .text)
            t.column("decided", .text)
            t.column("asked_of_you", .text)
            t.column("language", .text).notNull()
            t.column("is_hidden", .boolean).notNull().defaults(to: false)
            t.column("made_at", .datetime).notNull()
        }
        // Whether the thread's summary read the message: `message_ids` holds UUID strings.
        let covers = { (message: String) in
            let hex = "hex(\(message))"
            let text = "substr(\(hex), 1, 8) || '-' || substr(\(hex), 9, 4) || '-' || substr(\(hex), 13, 4) || '-' || substr(\(hex), 17, 4) || '-' || substr(\(hex), 21)"
            return "EXISTS (SELECT 1 FROM json_each(thread_summary.message_ids) WHERE json_each.value = \(text))"
        }
        try db.execute(sql: """
            CREATE TRIGGER thread_summary_message_insert AFTER INSERT ON message BEGIN
                DELETE FROM thread_summary WHERE thread_id = new.thread_id;
            END;
            CREATE TRIGGER thread_summary_message_delete AFTER DELETE ON message BEGIN
                DELETE FROM thread_summary WHERE thread_id = old.thread_id AND \(covers("old.id"));
            END;
            CREATE TRIGGER thread_summary_message_move AFTER UPDATE OF thread_id ON message
            WHEN old.thread_id IS NOT new.thread_id BEGIN
                DELETE FROM thread_summary WHERE thread_id IN (old.thread_id, new.thread_id);
            END;
            CREATE TRIGGER thread_summary_message_joins AFTER INSERT ON message_mailbox
            WHEN coalesce((SELECT role FROM mailbox WHERE id = new.mailbox_id), '') NOT IN ('drafts', 'trash', 'junk') BEGIN
                DELETE FROM thread_summary
                WHERE thread_id = (SELECT thread_id FROM message WHERE id = new.message_id) AND NOT \(covers("new.message_id"));
            END;
            """)
    }

    /// Task 2.1: queued actions, replayed in `position` order per account. The state is plain
    /// text so the queue can be filtered in SQL; kind and origin are JSON.
    private static func createOutbox(_ db: Database) throws {
        try db.create(table: "outbox") { t in
            t.primaryKey("id", .blob)
            t.column("account_id", .blob).notNull().indexed().references("account", onDelete: .cascade)
            t.column("position", .integer).notNull().indexed()
            t.column("kind", .text).notNull()
            t.column("origin", .text).notNull()
            t.column("needs_approval", .boolean).notNull()
            t.column("approved_at", .datetime)
            t.column("state", .text).notNull()
            t.column("failure_reason", .text)
            t.column("not_before", .datetime)
            t.column("attempts", .integer).notNull().defaults(to: 0)
            t.column("created_at", .datetime).notNull()
            t.column("modified_at", .datetime).notNull()
        }
    }

    /// Task 1.7: full-text search over subject, sender and body. Each row shares its rowid with
    /// its message; triggers keep it current through every write path, cascades included.
    private static func createSearchIndex(_ db: Database) throws {
        try db.create(virtualTable: "message_search", using: FTS5()) { t in
            t.tokenizer = .unicode61(diacritics: .remove)
            t.column("subject")
            t.column("sender")
            t.column("body")
        }
        let sender = { (row: String) in
            "coalesce(json_extract(\(row).from_address, '$.name'), '') || ' ' || coalesce(json_extract(\(row).from_address, '$.address'), '')"
        }
        try db.execute(sql: """
            INSERT INTO message_search (rowid, subject, sender, body)
                SELECT message.rowid, message.subject, \(sender("message")), coalesce(message_body.plain_text, '')
                FROM message LEFT JOIN message_body ON message_body.message_id = message.id;
            CREATE TRIGGER message_search_insert AFTER INSERT ON message BEGIN
                INSERT INTO message_search (rowid, subject, sender, body) VALUES (new.rowid, new.subject, \(sender("new")), '');
            END;
            CREATE TRIGGER message_search_update AFTER UPDATE OF subject, from_address ON message BEGIN
                UPDATE message_search SET subject = new.subject, sender = \(sender("new")) WHERE rowid = new.rowid;
            END;
            CREATE TRIGGER message_search_delete AFTER DELETE ON message BEGIN
                DELETE FROM message_search WHERE rowid = old.rowid;
            END;
            CREATE TRIGGER message_search_body_insert AFTER INSERT ON message_body BEGIN
                UPDATE message_search SET body = coalesce(new.plain_text, '')
                    WHERE rowid = (SELECT rowid FROM message WHERE id = new.message_id);
            END;
            CREATE TRIGGER message_search_body_delete AFTER DELETE ON message_body BEGIN
                UPDATE message_search SET body = '' WHERE rowid = (SELECT rowid FROM message WHERE id = old.message_id);
            END;
            """)
    }

    /// Task 1.1: accounts, mail and sync state. UUIDs are 16-byte blobs; JSON columns hold
    /// addresses and the sync status.
    private static func createMailTables(_ db: Database) throws {
        try db.create(table: "account") { t in
            t.primaryKey("id", .blob)
            t.column("provider", .text).notNull()
            t.column("service_name", .text).notNull()
            t.column("display_name", .text).notNull()
            t.column("address", .text).notNull()
            t.column("color_hex", .text).notNull()
            t.column("syncs_mail", .boolean).notNull()
            t.column("syncs_calendar", .boolean).notNull()
            t.column("agent_read", .boolean).notNull().defaults(to: false)
            t.column("agent_queue", .boolean).notNull().defaults(to: false)
            t.column("last_synced_at", .datetime)
            t.column("sync_status", .text).notNull()
        }
        try db.create(table: "mailbox") { t in
            t.primaryKey("id", .blob)
            t.column("account_id", .blob).notNull().indexed().references("account", onDelete: .cascade)
            t.column("name", .text).notNull()
            t.column("role", .text)
            t.column("provider_id", .text).notNull()
            t.column("unread_count", .integer).notNull().defaults(to: 0)
            t.uniqueKey(["account_id", "provider_id"])
        }
        try db.create(table: "thread") { t in
            t.primaryKey("id", .blob)
            t.column("account_id", .blob).notNull().indexed().references("account", onDelete: .cascade)
            t.column("provider_id", .text)
            t.column("subject", .text).notNull()
            t.column("last_message_at", .datetime).notNull()
        }
        try db.create(table: "message") { t in
            t.primaryKey("id", .blob)
            t.column("account_id", .blob).notNull().references("account", onDelete: .cascade)
            t.column("thread_id", .blob).notNull().indexed().references("thread")
            t.column("provider_id", .text).notNull()
            t.column("message_id_header", .text)
            t.column("from_address", .text).notNull()
            t.column("to_addresses", .text).notNull()
            t.column("cc_addresses", .text).notNull()
            t.column("subject", .text).notNull()
            t.column("snippet", .text).notNull()
            t.column("date", .datetime).notNull().indexed()
            t.column("is_read", .boolean).notNull()
            t.column("is_flagged", .boolean).notNull()
            t.column("list_unsubscribe", .text)
            t.column("list_unsubscribe_post", .text)
            t.column("list_id", .text)
            t.column("authentication", .text)
        }
        try db.create(index: "message_on_account_header", on: "message", columns: ["account_id", "message_id_header"])
        try db.create(table: "message_mailbox") { t in
            t.column("message_id", .blob).notNull().references("message", onDelete: .cascade)
            t.column("mailbox_id", .blob).notNull().indexed().references("mailbox", onDelete: .cascade)
            t.column("remote_uid", .text).notNull()
            t.column("resync_generation", .integer)
            t.primaryKey(["message_id", "mailbox_id"])
            t.uniqueKey(["mailbox_id", "remote_uid"])
        }
        try db.create(table: "message_reference") { t in
            t.column("message_id", .blob).notNull().indexed().references("message", onDelete: .cascade)
            t.column("header", .text).notNull().indexed()
        }
        try db.create(table: "message_body") { t in
            t.primaryKey("id", .blob)
            t.column("message_id", .blob).notNull().unique().references("message", onDelete: .cascade)
            t.column("plain_text", .text)
            t.column("sanitized_html", .text)
        }
        try db.create(table: "attachment") { t in
            t.primaryKey("id", .blob)
            t.column("message_id", .blob).notNull().indexed().references("message", onDelete: .cascade)
            t.column("filename", .text).notNull()
            t.column("mime_type", .text).notNull()
            t.column("byte_count", .integer).notNull()
            t.column("local_path", .text)
        }
        try db.create(table: "sync_state") { t in
            t.primaryKey("id", .blob)
            t.column("account_id", .blob).notNull().references("account", onDelete: .cascade)
            t.column("mailbox_id", .blob).references("mailbox", onDelete: .cascade)
            t.column("calendar_id", .blob)
            t.column("cursor", .text).notNull()
            t.column("resync_generation", .integer).notNull().defaults(to: 0)
            t.column("updated_at", .datetime).notNull()
            t.uniqueKey(["account_id", "mailbox_id"])
        }
        // Fermata-only (spec section 5). No foreign key to `message`: a snooze outlives a resync.
        try db.create(table: "snooze") { t in
            t.primaryKey("id", .blob)
            t.column("account_id", .blob).notNull().references("account", onDelete: .cascade)
            t.column("message_id_header", .text).notNull()
            t.column("until", .datetime).notNull()
            t.column("modified_at", .datetime).notNull()
            t.uniqueKey(["account_id", "message_id_header"])
        }
    }
}
