import GRDB

extension AppDatabase {
    /// Every schema change, in order. Never edit a shipped migration; add a new one.
    static var migrator: DatabaseMigrator {
        var migrator = DatabaseMigrator()
        migrator.registerMigration("v1", migrate: createMailTables)
        return migrator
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
