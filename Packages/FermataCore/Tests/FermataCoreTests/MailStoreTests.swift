import Foundation
import GRDB
import Testing
@testable import FermataCore

/// Task 1.1: one row per table survives a round trip, and an account takes its data with it.
struct MailStoreTests {
    /// Whole seconds: GRDB stores dates to the millisecond.
    static let now = Date(timeIntervalSince1970: 1_796_000_000)

    static func account(_ name: String = "Personal") -> Account {
        Account(id: UUID(), provider: .iCloud, serviceName: "iCloud", displayName: name, address: "\(name.lowercased())@example.test",
                colorHex: "#F09A1A", syncsMail: true, syncsCalendar: false)
    }

    static func inbox(_ account: Account) -> Mailbox {
        Mailbox(id: UUID(), accountID: account.id, name: "INBOX", role: .inbox, providerID: "INBOX", unreadCount: 0)
    }

    static func incoming(_ uid: String, header: String) -> IncomingMessage {
        IncomingMessage(
            remoteUID: uid, messageIDHeader: header, inReplyTo: nil, references: ["<root@example.test>"],
            providerThreadID: nil,
            from: EmailAddress(name: "Ana Novak", address: "ana@example.test"),
            to: [EmailAddress(name: nil, address: "you@example.test"), EmailAddress(name: "Luka", address: "luka@example.test")],
            cc: [], subject: "Q1 roadmap review", snippet: "", date: now, isRead: false, isFlagged: true,
            listUnsubscribe: "<https://lists.example.test/u>", listUnsubscribePost: "List-Unsubscribe=One-Click",
            listID: "<news.example.test>", authentication: .pass)
    }

    static func changes(_ account: Account, _ mailbox: Mailbox, _ upserted: [IncomingMessage], cursor: String) -> MailboxChanges {
        MailboxChanges(accountID: account.id, mailboxID: mailbox.id, upserted: upserted, removedRemoteUIDs: [],
                       cursor: cursor, resyncGeneration: nil, finishesResync: false)
    }

    @Test func roundTripsOneRowPerTable() throws {
        let store = MailStore(try AppDatabase.inMemory())
        let account = Self.account()
        let inbox = Self.inbox(account)
        try store.save(account)
        try store.saveMailboxes([inbox], for: account.id)
        try store.apply(Self.changes(account, inbox, [Self.incoming("1700000000-42-INBOX", header: "<one@example.test>")], cursor: "c1"))

        let message = try #require(try store.snapshot().messages.first)
        let body = MessageBody(id: UUID(), messageID: message.id, plainText: "Hello", sanitizedHTML: "<p>Hello</p>")
        let attachment = Attachment(id: UUID(), messageID: message.id, filename: "Poročilo.pdf", mimeType: "application/pdf",
                                    byteCount: 1024, localPath: nil)
        let snooze = Snooze(id: UUID(), accountID: account.id, messageIDHeader: "<one@example.test>",
                            until: Self.now.addingTimeInterval(3600), modifiedAt: Self.now)
        try store.saveBody(body, attachments: [attachment], snippet: "Hello")
        try store.save(snooze)

        let snapshot = try store.snapshot()
        #expect(snapshot.accounts == [account])
        var counted = inbox
        counted.unreadCount = 1
        #expect(snapshot.mailboxes == [counted], "the unread count is the messages', not the stored column")
        let saved = try #require(snapshot.messages.first)
        #expect(snapshot.messages.count == 1)
        #expect(saved.accountID == account.id)
        #expect(saved.mailboxIDs == [inbox.id])
        #expect(saved.messageIDHeader == "<one@example.test>")
        #expect(saved.from == EmailAddress(name: "Ana Novak", address: "ana@example.test"))
        #expect(saved.to.count == 2)
        #expect(saved.subject == "Q1 roadmap review")
        #expect(saved.snippet == "Hello")
        #expect(saved.date == Self.now)
        #expect(!saved.isRead && saved.isFlagged)
        #expect(saved.listUnsubscribePost == "List-Unsubscribe=One-Click")
        #expect(saved.listID == "<news.example.test>")
        #expect(saved.authentication == .pass)
        let thread = try #require(snapshot.threads.first)
        #expect(snapshot.threads.count == 1)
        #expect(thread.id == saved.threadID)
        #expect(thread.subject == "Q1 roadmap review")
        // Bodies stay in the database; the snapshot only names them (final review, I5).
        #expect(snapshot.bodiedMessageIDs == [saved.id])
        #expect(try store.body(of: saved.id) == body)
        #expect(try store.body(of: UUID()) == nil)
        #expect(snapshot.attachments == [attachment])
        #expect(snapshot.snoozes == [snooze])
        #expect(try store.syncState(account: account.id, mailbox: inbox.id)?.cursor == "c1")
    }

    /// Two copies with one Message-ID in the same mailbox (a list post that also reached you
    /// directly) stay two messages, and removing one keeps the other (final review, I1).
    @Test func sameMessageIDTwiceInAMailboxStaysTwoMessages() throws {
        let store = MailStore(try AppDatabase.inMemory())
        let account = Self.account()
        let inbox = Self.inbox(account)
        try store.save(account)
        try store.saveMailboxes([inbox], for: account.id)
        let header = "<dup@example.test>"
        try store.apply(Self.changes(account, inbox, [Self.incoming("u1", header: header), Self.incoming("u2", header: header)], cursor: "c1"))
        #expect(try store.snapshot().messages.count == 2)

        var removal = Self.changes(account, inbox, [], cursor: "c2")
        removal.removedRemoteUIDs = ["u2"]
        try store.apply(removal)
        try store.removeOrphanedMessages(account: account.id)

        #expect(try store.snapshot().messages.count == 1)
        let copies = try store.bodyQueue(account: account.id, limit: 10).map(\.remoteUID)
        #expect(copies == ["u1"])
    }

    /// RF-2 with a duplicate: after a UIDVALIDITY change both copies are found again under new
    /// UIDs, and neither is lost or doubled.
    @Test func fullPassKeepsBothCopiesOfADuplicate() throws {
        let store = MailStore(try AppDatabase.inMemory())
        let account = Self.account()
        let inbox = Self.inbox(account)
        try store.save(account)
        try store.saveMailboxes([inbox], for: account.id)
        let header = "<dup@example.test>"
        try store.apply(Self.changes(account, inbox, [Self.incoming("u1", header: header), Self.incoming("u2", header: header)], cursor: "c1"))
        let before = Set(try store.snapshot().messages.map(\.id))

        let generation = try store.beginFullPass(account: account.id, mailbox: inbox.id)
        try store.apply(MailboxChanges(
            accountID: account.id, mailboxID: inbox.id, upserted: [Self.incoming("n1", header: header), Self.incoming("n2", header: header)],
            removedRemoteUIDs: [], cursor: "c3", resyncGeneration: generation, finishesResync: true))
        try store.removeOrphanedMessages(account: account.id)

        #expect(Set(try store.snapshot().messages.map(\.id)) == before, "the same two rows, now under the new UIDs")
        #expect(Set(try store.bodyQueue(account: account.id, limit: 10).map(\.remoteUID)) == ["n1", "n2"])
    }

    /// The sidebar's unread numbers come from the messages, per mailbox (final review, I7).
    @Test func snapshotCountsUnreadPerMailbox() throws {
        let store = MailStore(try AppDatabase.inMemory())
        let account = Self.account()
        let inbox = Self.inbox(account)
        let archive = Mailbox(id: UUID(), accountID: account.id, name: "Archive", role: .archive, providerID: "Archive", unreadCount: 0)
        try store.save(account)
        try store.saveMailboxes([inbox, archive], for: account.id)
        var read = Self.incoming("i-3", header: "<3@example.test>")
        read.isRead = true
        try store.apply(Self.changes(account, inbox, [
            Self.incoming("i-1", header: "<1@example.test>"), Self.incoming("i-2", header: "<2@example.test>"), read,
        ], cursor: "c1"))
        try store.apply(Self.changes(account, archive, [Self.incoming("a-1", header: "<4@example.test>")], cursor: "c1"))

        let counts = Dictionary(uniqueKeysWithValues: try store.snapshot().mailboxes.map { ($0.id, $0.unreadCount) })
        #expect(counts == [inbox.id: 2, archive.id: 1])
    }

    /// Task 1.9: the account row tells a first sync from a finished one by `lastSyncedAt`.
    @Test func syncStatusCanStampLastSynced() throws {
        let store = MailStore(try AppDatabase.inMemory())
        var account = Self.account("Personal")
        account.syncStatus = .needsSignIn
        try store.save(account)

        try store.setSyncStatus(.ok, for: account.id, syncedAt: Self.now)
        #expect(try store.accounts().first?.syncStatus == .ok)
        #expect(try store.accounts().first?.lastSyncedAt == Self.now)

        try store.setSyncStatus(.needsSignIn, for: account.id)
        #expect(try store.accounts().first?.lastSyncedAt == Self.now, "a status alone keeps the stamp")
    }

    /// Owner's decision (2026-12-02): each account carries the name its sent mail shows; a
    /// blank name means the bare address.
    @Test func senderNameIsKeptPerAccount() throws {
        let store = MailStore(try AppDatabase.inMemory())
        let work = Self.account("Work"), personal = Self.account("Personal")
        try store.save(work)
        try store.save(personal)

        try store.setSenderName("  Maja Kranjc \n", for: work.id)
        #expect(try store.accounts().first { $0.id == work.id }?.senderName == "Maja Kranjc")
        #expect(try store.accounts().first { $0.id == personal.id }?.senderName == nil)

        try store.setSenderName("   ", for: work.id)
        #expect(try store.accounts().first { $0.id == work.id }?.senderName == nil)
    }

    /// Final review I4: a draft saved to the server, then sent with changes. The Sent copy
    /// shares its Message-ID, so it joins the draft's row, and that row takes what was sent.
    @Test func sentCopyRefreshesARowKnownOnlyFromDrafts() throws {
        let store = MailStore(try AppDatabase.inMemory())
        let account = Self.account()
        let drafts = Mailbox(id: UUID(), accountID: account.id, name: "Drafts", role: .drafts, providerID: "Drafts", unreadCount: 0)
        let sent = Mailbox(id: UUID(), accountID: account.id, name: "Sent Messages", role: .sent, providerID: "Sent Messages", unreadCount: 0)
        try store.save(account)
        try store.saveMailboxes([drafts, sent], for: account.id)
        var draft = Self.incoming("d-1", header: "<m1@example.test>")
        draft.subject = "Old draft"
        try store.apply(Self.changes(account, drafts, [draft], cursor: "c1"))
        let row = try #require(try store.snapshot().messages.first)
        try store.saveBody(MessageBody(id: UUID(), messageID: row.id, plainText: "old text", sanitizedHTML: nil))

        var copy = Self.incoming("s-1", header: "<m1@example.test>")
        copy.subject = "As sent"
        copy.cc = [EmailAddress(name: "Luka", address: "luka@example.test")]
        try store.apply(Self.changes(account, sent, [copy], cursor: "c1"))

        let after = try #require(try store.snapshot().messages.first)
        #expect(after.id == row.id)
        #expect(after.subject == "As sent")
        #expect(after.cc.map(\.address) == ["luka@example.test"])
        #expect(try store.body(of: row.id) == nil, "the old text goes; the sent copy's body downloads next")
    }

    /// Phase 3 final review C1: a Gmail draft sent from Fermata. Gmail lists the draft in Drafts
    /// and All Mail; after the send, All Mail's changes remove the draft's copy and add the sent
    /// one. The row stays one message, with its ID, its snooze and the outbox actions that name
    /// it, and takes the sent copy's headers.
    @Test func copyReplacedInOneChangeSetKeepsItsRowAndState() throws {
        let store = MailStore(try AppDatabase.inMemory())
        let account = Self.account()
        let drafts = Mailbox(id: UUID(), accountID: account.id, name: "Drafts", role: .drafts, providerID: "DRAFT", unreadCount: 0)
        let sent = Mailbox(id: UUID(), accountID: account.id, name: "Sent", role: .sent, providerID: "SENT", unreadCount: 0)
        let allMail = Mailbox(id: UUID(), accountID: account.id, name: "All Mail", role: .archive, providerID: "ALL", unreadCount: 0)
        try store.save(account)
        try store.saveMailboxes([drafts, sent, allMail], for: account.id)
        var draft = Self.incoming("d-1", header: "<m1@example.test>")
        draft.subject = "Draft"
        try store.apply(Self.changes(account, drafts, [draft], cursor: "c1"))
        try store.apply(Self.changes(account, allMail, [draft], cursor: "c1"))
        let row = try #require(try store.snapshot().messages.first)
        try store.saveBody(MessageBody(id: UUID(), messageID: row.id, plainText: "draft text", sanitizedHTML: nil))
        let snooze = Snooze(id: UUID(), accountID: account.id, messageIDHeader: "<m1@example.test>", until: Self.now, modifiedAt: Self.now)
        try store.save(snooze)
        let flag = OutboxAction(
            id: UUID(), accountID: account.id, kind: .flag(messageIDs: [row.id], isFlagged: true), origin: .agent(clientID: UUID()),
            needsApproval: true, approvedAt: nil, state: .queued, createdAt: Self.now, modifiedAt: Self.now)
        try store.enqueue(flag)

        var copy = Self.incoming("s-1", header: "<m1@example.test>")
        copy.subject = "As sent"
        try store.apply(Self.changes(account, sent, [copy], cursor: "c2"))
        var draftGone = Self.changes(account, drafts, [], cursor: "c2")
        draftGone.removedRemoteUIDs = ["d-1"]
        try store.apply(draftGone)
        var replaced = Self.changes(account, allMail, [copy], cursor: "c2")
        replaced.removedRemoteUIDs = ["d-1"]
        try store.apply(replaced)
        try store.removeOrphanedMessages(account: account.id)

        let snapshot = try store.snapshot()
        #expect(snapshot.messages.map(\.id) == [row.id], "one message, the draft's row")
        #expect(Set(snapshot.messages.first?.mailboxIDs ?? []) == [sent.id, allMail.id])
        #expect(snapshot.messages.first?.subject == "As sent")
        #expect(try store.body(of: row.id) == nil, "the draft's text goes; the sent copy's body downloads next")
        #expect(snapshot.snoozes == [snooze])
        #expect(try store.outbox(account: account.id).map(\.kind) == [.flag(messageIDs: [row.id], isFlagged: true)])
    }

    /// A draft saved again keeps its Message-ID, so one change set adds the new copy and removes
    /// the old. The row stays and takes the new copy's headers, as a new row would have.
    @Test func draftSavedAgainTakesTheNewCopysHeaders() throws {
        let store = MailStore(try AppDatabase.inMemory())
        let account = Self.account()
        let drafts = Mailbox(id: UUID(), accountID: account.id, name: "Drafts", role: .drafts, providerID: "Drafts", unreadCount: 0)
        try store.save(account)
        try store.saveMailboxes([drafts], for: account.id)
        var first = Self.incoming("d-1", header: "<m1@example.test>")
        first.subject = "First"
        try store.apply(Self.changes(account, drafts, [first], cursor: "c1"))
        let row = try #require(try store.snapshot().messages.first)
        try store.saveBody(MessageBody(id: UUID(), messageID: row.id, plainText: "first text", sanitizedHTML: nil))

        var second = Self.incoming("d-2", header: "<m1@example.test>")
        second.subject = "Second"
        var saved = Self.changes(account, drafts, [second], cursor: "c2")
        saved.removedRemoteUIDs = ["d-1"]
        try store.apply(saved)

        let snapshot = try store.snapshot()
        #expect(snapshot.messages.map(\.id) == [row.id])
        #expect(snapshot.messages.first?.subject == "Second")
        #expect(snapshot.threads.map(\.subject) == ["Second"])
        #expect(try store.body(of: row.id) == nil, "the old text goes; the new copy's body downloads next")
        #expect(try store.bodyQueue(account: account.id, limit: 10).map(\.remoteUID) == ["d-2"])
    }

    /// Any other merge (a move, a copy elsewhere) keeps the row as it is.
    @Test func otherMergesKeepTheirHeaders() throws {
        let store = MailStore(try AppDatabase.inMemory())
        let account = Self.account()
        let inbox = Self.inbox(account)
        let archive = Mailbox(id: UUID(), accountID: account.id, name: "Archive", role: .archive, providerID: "Archive", unreadCount: 0)
        try store.save(account)
        try store.saveMailboxes([inbox, archive], for: account.id)
        try store.apply(Self.changes(account, inbox, [Self.incoming("i-1", header: "<m1@example.test>")], cursor: "c1"))
        var copy = Self.incoming("a-1", header: "<m1@example.test>")
        copy.subject = "Changed elsewhere"
        try store.apply(Self.changes(account, archive, [copy], cursor: "c1"))

        #expect(try store.snapshot().messages.first?.subject == "Q1 roadmap review")
    }

    /// Final review I7: a message's Reply-To is kept for replies.
    @Test func replyToIsKept() throws {
        let store = MailStore(try AppDatabase.inMemory())
        let account = Self.account()
        let inbox = Self.inbox(account)
        try store.save(account)
        try store.saveMailboxes([inbox], for: account.id)
        var incoming = Self.incoming("u1", header: "<one@example.test>")
        incoming.replyTo = [EmailAddress(name: "Team", address: "team@example.test")]
        try store.apply(Self.changes(account, inbox, [incoming], cursor: "c1"))

        #expect(try store.snapshot().messages.first?.replyTo == [EmailAddress(name: "Team", address: "team@example.test")])
    }

    @Test func deletingAnAccountRemovesEverythingItOwns() throws {
        let database = try AppDatabase.inMemory()
        let store = MailStore(database)
        var kept: Account?
        for (index, name) in ["Personal", "Work"].enumerated() {
            let account = Self.account(name)
            let inbox = Self.inbox(account)
            try store.save(account)
            try store.saveMailboxes([inbox], for: account.id)
            try store.apply(Self.changes(account, inbox, [Self.incoming("1-\(index)-INBOX", header: "<\(name)@example.test>")], cursor: "c"))
            let message = try #require(try store.snapshot().messages.first { $0.accountID == account.id })
            try store.saveBody(MessageBody(id: UUID(), messageID: message.id, plainText: "x", sanitizedHTML: nil),
                               attachments: [Attachment(id: UUID(), messageID: message.id, filename: "a", mimeType: "text/plain", byteCount: 1, localPath: nil)])
            try store.save(Snooze(id: UUID(), accountID: account.id, messageIDHeader: "<\(name)@example.test>", until: Self.now, modifiedAt: Self.now))
            if name == "Work" { kept = account }
        }
        let removed = try #require(try store.snapshot().accounts.first { $0.displayName == "Personal" })

        try store.deleteAccount(removed.id)

        let snapshot = try store.snapshot()
        #expect(snapshot.accounts.map(\.id) == [kept?.id])
        #expect(snapshot.mailboxes.allSatisfy { $0.accountID == kept?.id } && snapshot.mailboxes.count == 1)
        #expect(snapshot.threads.count == 1 && snapshot.messages.count == 1 && snapshot.bodiedMessageIDs.count == 1)
        #expect(snapshot.attachments.count == 1 && snapshot.snoozes.count == 1)
        let leftovers = try database.writer.read { db in
            try ["message_mailbox", "message_reference", "sync_state"].map { try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM \($0)") ?? -1 }
        }
        #expect(leftovers == [1, 1, 1])
    }

    @Test func snapshotsReportAWrite() async throws {
        let store = MailStore(try AppDatabase.inMemory())
        var updates = store.snapshots().makeAsyncIterator()
        #expect(try await updates.next()?.accounts.isEmpty == true)
        let account = Self.account()
        try store.save(account)
        #expect(try await updates.next()?.accounts == [account])
    }
}
