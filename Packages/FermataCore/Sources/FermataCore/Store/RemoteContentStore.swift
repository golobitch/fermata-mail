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
