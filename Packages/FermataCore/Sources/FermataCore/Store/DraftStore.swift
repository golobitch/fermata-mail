import Foundation
import GRDB

/// Task 2.4: drafts, the records Compose edits.
extension MailStore {
    public func save(_ draft: Draft) throws {
        try writer.write { db in try DraftRecord(draft).upsert(db) }
    }

    public func draft(_ id: Draft.ID) throws -> Draft? {
        try writer.read { db in try DraftRecord.fetchOne(db, key: id)?.model }
    }

    /// The local draft behind a copy in Drafts (final review I5).
    public func draft(messageIDHeader: String, account: Account.ID) throws -> Draft? {
        try writer.read { db in
            try DraftRecord.filter(Column("message_id_header") == messageIDHeader && Column("account_id") == account).fetchOne(db)?.model
        }
    }

    public func deleteDraft(_ id: Draft.ID) throws {
        _ = try writer.write { db in try DraftRecord.deleteOne(db, key: id) }
    }
}
