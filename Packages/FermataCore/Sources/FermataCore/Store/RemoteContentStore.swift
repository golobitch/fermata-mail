import Foundation
import GRDB

/// Task 2.7: "Always for this sender". Fermata-only state, keyed by UUID with a modified-at, so
/// it can sync in v2; one row per lower-cased address.
extension MailStore {
    public func allowRemoteContent(from address: String) throws {
        let key = address.lowercased()
        try writer.write { db in
            try db.execute(
                sql: """
                    INSERT INTO remote_content_sender (id, address, modified_at) VALUES (?, ?, ?)
                    ON CONFLICT(address) DO UPDATE SET modified_at = excluded.modified_at
                    """,
                arguments: [UUID(), key, Date()])
        }
    }

    public func allowsRemoteContent(from address: String) throws -> Bool {
        try writer.read { db in
            try Bool.fetchOne(db, sql: "SELECT EXISTS (SELECT 1 FROM remote_content_sender WHERE address = ?)", arguments: [address.lowercased()]) ?? false
        }
    }
}

/// Task 2.8: received attachments, fetched on first open and kept on disk.
extension MailStore {
    public func attachment(_ id: Attachment.ID) throws -> Attachment? {
        try writer.read { db in try AttachmentRecord.fetchOne(db, key: id)?.model }
    }

    public func setLocalPath(_ path: String, for id: Attachment.ID) throws {
        try writer.write { db in
            try AttachmentRecord.filter(Column("id") == id).updateAll(db, Column("local_path").set(to: path))
        }
    }
}
