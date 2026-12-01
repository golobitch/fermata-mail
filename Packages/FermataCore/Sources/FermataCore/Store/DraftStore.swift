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

    public func deleteDraft(_ id: Draft.ID) throws {
        _ = try writer.write { db in try DraftRecord.deleteOne(db, key: id) }
    }
}
