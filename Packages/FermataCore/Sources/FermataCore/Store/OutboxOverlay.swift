import Foundation
import GRDB

/// One copy of a message: the mailbox it sits in and its UID there (task 2.2).
public struct MessageCopy: Sendable, Hashable {
    public var mailbox: Mailbox
    public var remoteUID: String

    public init(mailbox: Mailbox, remoteUID: String) {
        self.mailbox = mailbox
        self.remoteUID = remoteUID
    }
}

/// Task 2.2 (plan call 1): pending actions laid over the synced state, so the screen changes at
/// once and a sync pass that still sees the old state can't undo it (RF2-1). Synced rows are
/// never edited to fake a result: `MailStore.markDone` writes the confirmed one.
enum OutboxOverlay {
    /// Actions that show: queued or running, and not waiting for approval.
    static func pending(_ db: Database) throws -> [OutboxAction] {
        try OutboxRecord
            .filter(Column("state") == "queued" || Column("state") == "running")
            .filter(Column("needs_approval") == false || Column("approved_at") != nil)
            .order(Column("position"))
            .fetchAll(db).map(\.model)
    }

    static func apply(_ actions: [OutboxAction], to messages: inout [Message], mailboxes: [Mailbox]) {
        guard !actions.isEmpty else { return }
        let positions = Dictionary(uniqueKeysWithValues: messages.indices.map { (messages[$0].id, $0) })
        for action in actions {
            let roles = Roles(account: action.accountID, mailboxes: mailboxes)
            func change(_ ids: [UUID], _ edit: (inout Message) -> Void) {
                for id in ids { if let index = positions[id] { edit(&messages[index]) } }
            }
            switch action.kind {
            case .archive(let ids):
                change(ids) { message in
                    message.mailboxIDs.removeAll { roles.inboxes.contains($0) }
                    if let archive = roles.archive, !message.mailboxIDs.contains(archive) { message.mailboxIDs.append(archive) }
                }
            case .delete(let ids):
                change(ids) { $0.mailboxIDs = roles.trash.map { [$0] } ?? [] }
            case .move(let ids, let destination):
                change(ids) { $0.mailboxIDs = [destination] }
            case .flag(let ids, let flagged):
                change(ids) { $0.isFlagged = flagged }
            case .markRead(let ids, let read):
                change(ids) { $0.isRead = read }
            case .send, .snooze, .rsvp, .upsertEvent, .unsubscribe, .saveDraft, .deleteDraft:
                break
            }
        }
    }

    /// What a finished action leaves in the synced rows, written as it is marked done.
    static func confirm(_ action: OutboxAction, _ db: Database) throws {
        let roles = Roles(account: action.accountID, mailboxes: try MailboxRecord.filter(Column("account_id") == action.accountID).fetchAll(db).map(\.model))
        func dropCopies(_ ids: [UUID], where keep: (UUID) -> Bool) throws {
            for membership in try MessageMailboxRecord.filter(ids.contains(Column("message_id"))).fetchAll(db) where !keep(membership.mailboxID) {
                try membership.delete(db)
            }
        }
        switch action.kind {
        case .archive(let ids):
            try dropCopies(ids) { !roles.inboxes.contains($0) }
        case .delete(let ids):
            try dropCopies(ids) { $0 == roles.trash }
        case .move(let ids, let destination):
            try dropCopies(ids) { $0 == destination }
        case .flag(let ids, let flagged):
            try MessageRecord.filter(ids.contains(Column("id"))).updateAll(db, Column("is_flagged").set(to: flagged))
        case .markRead(let ids, let read):
            try MessageRecord.filter(ids.contains(Column("id"))).updateAll(db, Column("is_read").set(to: read))
        case .send(let draftID):
            // Task 2.4: once sent, the draft is gone.
            _ = try DraftRecord.deleteOne(db, key: draftID)
        case .snooze, .rsvp, .upsertEvent, .unsubscribe, .saveDraft, .deleteDraft:
            break
        }
    }

    private struct Roles {
        let inboxes: Set<UUID>
        let archive: UUID?
        let trash: UUID?

        init(account: UUID, mailboxes: [Mailbox]) {
            let own = mailboxes.filter { $0.accountID == account }
            inboxes = Set(own.filter { $0.role == .inbox }.map(\.id))
            archive = own.first { $0.role == .archive }?.id
            trash = own.first { $0.role == .trash }?.id
        }
    }
}

extension MailStore {
    /// Where the message sits on the server, one entry per copy.
    public func copies(of message: Message.ID) throws -> [MessageCopy] {
        try writer.read { db in
            let mailboxes = Dictionary(uniqueKeysWithValues: try MailboxRecord.fetchAll(db).map { ($0.id, $0.model) })
            return try MessageMailboxRecord.filter(Column("message_id") == message).fetchAll(db).compactMap { membership in
                mailboxes[membership.mailboxID].map { MessageCopy(mailbox: $0, remoteUID: membership.remoteUID) }
            }
        }
    }

    /// The Message-IDs the message refers to, in the order its headers gave them (a reply's References).
    public func references(of message: Message.ID) throws -> [String] {
        try writer.read { db in
            try String.fetchAll(db, sql: "SELECT header FROM message_reference WHERE message_id = ? ORDER BY rowid", arguments: [message])
        }
    }

    public func mailboxes(account: Account.ID) throws -> [Mailbox] {
        try writer.read { db in try MailboxRecord.filter(Column("account_id") == account).order(sql: "rowid").fetchAll(db).map(\.model) }
    }
}
