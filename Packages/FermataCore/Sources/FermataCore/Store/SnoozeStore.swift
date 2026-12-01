import Foundation
import GRDB

/// Task 2.4: snoozes are local only (answer 2): the message stays in the server's inbox and
/// Fermata hides it until the time.
extension MailStore {
    /// One snooze per message, keyed by its account and Message-ID; a second replaces the first.
    public func snooze(_ messages: [Message.ID], until: Date) throws {
        try writer.write { db in
            for record in try MessageRecord.filter(messages.contains(Column("id"))).fetchAll(db) {
                guard let header = record.messageIDHeader else { continue }
                try SnoozeRecord.filter(Column("account_id") == record.accountID && Column("message_id_header") == header).deleteAll(db)
                try SnoozeRecord(Snooze(id: UUID(), accountID: record.accountID, messageIDHeader: header, until: until, modifiedAt: Date())).insert(db)
            }
        }
    }

    public func unsnooze(_ messages: [Message.ID]) throws {
        try writer.write { db in
            for record in try MessageRecord.filter(messages.contains(Column("id"))).fetchAll(db) {
                guard let header = record.messageIDHeader else { continue }
                try SnoozeRecord.filter(Column("account_id") == record.accountID && Column("message_id_header") == header).deleteAll(db)
            }
        }
    }

    /// A returned snooze stays, keeping the message at the top of its inbox, until it is opened.
    public func clearReturnedSnooze(of message: Message.ID, now: Date) throws {
        try writer.write { db in
            guard let record = try MessageRecord.fetchOne(db, key: message), let header = record.messageIDHeader else { return }
            try SnoozeRecord
                .filter(Column("account_id") == record.accountID && Column("message_id_header") == header && Column("until") <= now)
                .deleteAll(db)
        }
    }
}
