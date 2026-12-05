import Foundation
import GRDB
import Testing
@testable import FermataCore

/// What a summary reads from the store (spec section 15): a thread's messages, their stored
/// text, the account's mailboxes and the reader.
struct SummaryStoreTests {
    let database: AppDatabase
    let mail: MailStore
    let account: Account
    let inbox: Mailbox

    init() throws {
        database = try AppDatabase.inMemory()
        mail = MailStore(database)
        var account = MailStoreTests.account("Work")
        account.senderName = "Nina Kralj"
        self.account = account
        inbox = MailStoreTests.inbox(account)
        try mail.save(account)
        try mail.saveMailboxes([inbox], for: account.id)
    }

    private func incoming(_ uid: String, _ header: String, replyingTo parent: String? = nil, from: EmailAddress, minutes: Double) -> IncomingMessage {
        IncomingMessage(
            remoteUID: uid, messageIDHeader: header, inReplyTo: parent, references: parent.map { [$0] } ?? [],
            providerThreadID: nil, from: from, to: [EmailAddress(name: nil, address: account.address)], cc: [],
            subject: parent == nil ? "Pricing page copy" : "Re: Pricing page copy", snippet: "",
            date: MailStoreTests.now.addingTimeInterval(minutes * 60), isRead: true, isFlagged: false,
            listUnsubscribe: nil, listUnsubscribePost: nil, listID: nil, authentication: nil)
    }

    private func save(_ messages: [IncomingMessage]) throws {
        try mail.apply(MailStoreTests.changes(account, inbox, messages, cursor: "c1"))
    }

    @Test func materialHoldsTheThreadsMessagesBodiesAndReader() throws {
        let hana = EmailAddress(name: "Hana Kos", address: "hana@example.test")
        try save([
            incoming("1", "<one@example.test>", from: hana, minutes: 0),
            incoming("2", "<two@example.test>", replyingTo: "<one@example.test>", from: hana, minutes: 30),
        ])
        let first = try #require(try mail.snapshot().messages.first { $0.messageIDHeader == "<one@example.test>" })
        try mail.saveBody(MessageBody(id: UUID(), messageID: first.id, plainText: "The Limits section needs a rewrite.", sanitizedHTML: nil))

        let store = SummaryStore(database)
        let thread = try #require(try store.threads().first)
        let material = try #require(try store.material(of: thread.id))

        #expect(material.thread.subject == "Pricing page copy")
        #expect(material.messages.count == 2)
        #expect(material.bodies.keys.sorted() == [first.id])
        #expect(material.mailboxes == [inbox])
        #expect(material.reader == EmailAddress(name: "Nina Kralj", address: account.address))
        let text = material.text
        #expect(text.entries.map(\.text) == ["The Limits section needs a rewrite."])
        #expect(text.missing.count == 1)
    }

    @Test func threadsNewestFirst() throws {
        let ana = EmailAddress(name: "Ana Novak", address: "ana@example.test")
        try save([
            incoming("1", "<old@example.test>", from: ana, minutes: 0),
            incoming("2", "<new@example.test>", from: ana, minutes: 90),
        ])
        let store = SummaryStore(database)
        let threads = try store.threads()
        #expect(threads.count == 2)
        #expect(threads[0].lastMessageAt > threads[1].lastMessageAt)
    }

    @Test func unknownThreadIsNil() throws {
        #expect(try SummaryStore(database).material(of: UUID()) == nil)
    }

    /// S6: the reading pane shows a message; its card is its thread's.
    @Test func messageNamesItsThread() throws {
        let ana = EmailAddress(name: "Ana Novak", address: "ana@example.test")
        try save([incoming("1", "<one@example.test>", from: ana, minutes: 0)])
        let store = SummaryStore(database)
        let thread = try #require(try store.threads().first)
        let message = try #require(try store.material(of: thread.id)?.messages.first)
        #expect(try store.thread(ofMessage: message.id) == thread.id)
        #expect(try store.thread(ofMessage: UUID()) == nil)
    }

    // MARK: The cache (spec section 15, "Keeping a summary")

    private let hana = EmailAddress(name: "Hana Kos", address: "hana@example.test")
    private let luka = EmailAddress(name: "Luka Zupan", address: "luka@example.test")

    /// The Pricing thread's first two messages, and its ID with every message's.
    private func pricingThread() throws -> (thread: MailThread.ID, messages: Set<Message.ID>) {
        try save([
            incoming("1", "<one@example.test>", from: hana, minutes: 0),
            incoming("2", "<two@example.test>", replyingTo: "<one@example.test>", from: luka, minutes: 30),
        ])
        return try threadAndMessages(subject: "Pricing page copy")
    }

    private func threadAndMessages(subject: String, in database: AppDatabase? = nil) throws -> (thread: MailThread.ID, messages: Set<Message.ID>) {
        let store = SummaryStore(database ?? self.database)
        let thread = try #require(try store.threads().first { $0.subject == subject })
        let material = try #require(try store.material(of: thread.id))
        return (thread.id, Set(material.messages.map(\.id)))
    }

    private func summary(of thread: MailThread.ID, covering messages: Set<Message.ID>, in language: String = "en") -> ThreadSummary {
        ThreadSummary(
            id: UUID(), threadID: thread, messageIDs: Array(messages),
            parts: SummaryParts(
                whereItStands: "The prices match the contract; Limits and Add-ons still read like a spec sheet.",
                decided: "The prices stay as they are.",
                askedOfYou: "Luka wants Limits and Add-ons rewritten by Wednesday."),
            language: Locale.Language(identifier: language), isHidden: false, madeAt: MailStoreTests.now)
    }

    /// Keeps a summary of the thread as it stands, covering every message.
    @discardableResult
    private func keep(_ thread: (thread: MailThread.ID, messages: Set<Message.ID>)) throws -> ThreadSummary {
        let summary = summary(of: thread.thread, covering: thread.messages)
        #expect(try SummaryStore(database).keep(summary, startedFrom: thread.messages))
        return summary
    }

    @Test func keptSummaryIsReadBack() throws {
        let pricing = try pricingThread()
        let kept = try keep(pricing)
        let read = try #require(try SummaryStore(database).summary(of: pricing.thread))
        #expect(read == kept)
        #expect(read.messageIDs == pricing.messages.sorted())
        #expect(try SummaryStore(database).summary(of: UUID()) == nil)
    }

    @Test func keptSummarySurvivesReopening() throws {
        let url = StoreMigrationTests.temporaryFile()
        defer { StoreMigrationTests.remove(url) }
        let file = try AppDatabase.open(at: url)
        let mail = MailStore(file)
        try mail.save(account)
        try mail.saveMailboxes([inbox], for: account.id)
        try mail.apply(MailStoreTests.changes(account, inbox, [incoming("1", "<one@example.test>", from: hana, minutes: 0)], cursor: "c1"))
        let pricing = try threadAndMessages(subject: "Pricing page copy", in: file)
        let kept = summary(of: pricing.thread, covering: pricing.messages)
        #expect(try SummaryStore(file).keep(kept, startedFrom: pricing.messages))
        try SummaryStore(file).setHidden(true, for: pricing.thread)
        try file.close()

        let reopened = try AppDatabase.open(at: url)
        defer { try? reopened.close() }
        var expected = kept
        expected.isHidden = true
        #expect(try SummaryStore(reopened).summary(of: pricing.thread) == expected)
    }

    @Test func keptSummaryKeepsItsLanguage() throws {
        let pricing = try pricingThread()
        for language in ["de", "zh-Hans", "en-GB"] {
            let kept = summary(of: pricing.thread, covering: pricing.messages, in: language)
            #expect(try SummaryStore(database).keep(kept, startedFrom: pricing.messages))
            #expect(try SummaryStore(database).summary(of: pricing.thread)?.language == Locale.Language(identifier: language), "\(language)")
        }
    }

    /// A new summary of the same thread, in another language for example, replaces the kept one.
    @Test func keepingAgainReplacesTheKeptOne() throws {
        let pricing = try pricingThread()
        try keep(pricing)
        let german = summary(of: pricing.thread, covering: pricing.messages, in: "de")
        #expect(try SummaryStore(database).keep(german, startedFrom: pricing.messages))
        #expect(try SummaryStore(database).summary(of: pricing.thread) == german)
        #expect(try summaryRows() == 1)
    }

    @Test func newMessageInThreadDropsIt() throws {
        let pricing = try pricingThread()
        try keep(pricing)
        try save([incoming("3", "<three@example.test>", replyingTo: "<two@example.test>", from: hana, minutes: 60)])
        #expect(try SummaryStore(database).summary(of: pricing.thread) == nil)
    }

    @Test func deletedCoveredMessageDropsIt() throws {
        let pricing = try pricingThread()
        try keep(pricing)
        try remove(uid: "2")
        #expect(try SummaryStore(database).summary(of: pricing.thread) == nil)
    }

    /// A message the summary didn't read, such as a draft, can go without changing it.
    @Test func deletedMessageItDoesNotCoverLeavesIt() throws {
        let pricing = try pricingThread()
        let first = try #require(try mail.snapshot().messages.first { $0.messageIDHeader == "<one@example.test>" })
        let kept = summary(of: pricing.thread, covering: [first.id])
        #expect(try SummaryStore(database).keep(kept, startedFrom: pricing.messages))
        try remove(uid: "2")
        #expect(try SummaryStore(database).summary(of: pricing.thread) == kept)
    }

    /// Threading moves messages between threads only when it merges them; this moves one
    /// directly, so the rule is seen on its own. Both threads change: one loses a message the
    /// summary read, the other gains one.
    @Test func messageMovedToAnotherThreadDropsIt() throws {
        let pricing = try pricingThread()
        try keep(pricing)
        try save([incoming("9", "<lunch@example.test>", from: luka, minutes: 90)])
        try database.writer.write { db in
            try db.execute(sql: "UPDATE thread SET subject = 'Lunch' WHERE id = (SELECT thread_id FROM message WHERE provider_id = '9')")
        }
        let lunch = try threadAndMessages(subject: "Lunch")
        try keep(lunch)
        let second = try #require(try mail.snapshot().messages.first { $0.messageIDHeader == "<two@example.test>" })
        try database.writer.write { db in
            try db.execute(sql: "UPDATE message SET thread_id = ? WHERE id = ?", arguments: [lunch.thread, second.id])
        }
        #expect(try SummaryStore(database).summary(of: pricing.thread) == nil)
        #expect(try SummaryStore(database).summary(of: lunch.thread) == nil)
    }

    @Test func messageInAnotherThreadLeavesIt() throws {
        let pricing = try pricingThread()
        let kept = try keep(pricing)
        try save([incoming("9", "<lunch@example.test>", from: luka, minutes: 90)])
        #expect(try SummaryStore(database).summary(of: pricing.thread) == kept)
    }

    @Test func deletingTheThreadDropsIt() throws {
        let pricing = try pricingThread()
        try keep(pricing)
        try mail.apply(MailboxChanges(
            accountID: account.id, mailboxID: inbox.id, upserted: [], removedRemoteUIDs: ["1", "2"],
            cursor: "c2", resyncGeneration: nil, finishesResync: false))
        try mail.removeOrphanedMessages(account: account.id)
        #expect(try SummaryStore(database).threads().isEmpty)
        #expect(try summaryRows() == 0)
    }

    /// A reply drafted in another app sits in the thread as a draft, which the summary leaves
    /// out. Once it is sent, the same row becomes the sent message: the thread has gained a
    /// message without one being added. Sync may see the Sent copy first or the draft go first.
    @Test(arguments: [false, true]) func draftSentElsewhereDropsIt(draftGoesFirst: Bool) throws {
        let drafts = Mailbox(id: UUID(), accountID: account.id, name: "Drafts", role: .drafts, providerID: "Drafts", unreadCount: 0)
        let sent = Mailbox(id: UUID(), accountID: account.id, name: "Sent", role: .sent, providerID: "Sent", unreadCount: 0)
        try mail.saveMailboxes([inbox, drafts, sent], for: account.id)
        let pricing = try pricingThread()
        let nina = EmailAddress(name: "Nina Kralj", address: account.address)
        try mail.apply(MailStoreTests.changes(
            account, drafts, [incoming("d1", "<reply@example.test>", replyingTo: "<two@example.test>", from: nina, minutes: 45)], cursor: "d"))
        let withDraft = try threadAndMessages(subject: "Pricing page copy")
        #expect(withDraft.messages.count == 3)
        let kept = summary(of: pricing.thread, covering: pricing.messages)
        #expect(try SummaryStore(database).keep(kept, startedFrom: pricing.messages), "started from the messages it reads")
        #expect(try SummaryStore(database).summary(of: pricing.thread) == kept)

        let draftGoes = MailboxChanges(
            accountID: account.id, mailboxID: drafts.id, upserted: [], removedRemoteUIDs: ["d1"],
            cursor: "d2", resyncGeneration: nil, finishesResync: false)
        let sentArrives = MailStoreTests.changes(
            account, sent, [incoming("s1", "<reply@example.test>", replyingTo: "<two@example.test>", from: nina, minutes: 50)], cursor: "s")
        if draftGoesFirst {
            try mail.apply(draftGoes)
            try mail.apply(sentArrives)
        } else {
            try mail.apply(sentArrives)
            #expect(try SummaryStore(database).summary(of: pricing.thread) == nil)
            try mail.apply(draftGoes)
        }
        #expect(try threadAndMessages(subject: "Pricing page copy").messages == withDraft.messages)
        #expect(try SummaryStore(database).summary(of: pricing.thread) == nil)
    }

    /// A message only in Trash is left out; taken out of Trash, it would be read.
    @Test func messageTakenOutOfTrashDropsIt() throws {
        let trash = Mailbox(id: UUID(), accountID: account.id, name: "Trash", role: .trash, providerID: "Trash", unreadCount: 0)
        try mail.saveMailboxes([inbox, trash], for: account.id)
        let pricing = try pricingThread()
        try mail.apply(MailStoreTests.changes(
            account, trash, [incoming("t1", "<three@example.test>", replyingTo: "<two@example.test>", from: hana, minutes: 60)], cursor: "t"))
        #expect(try threadAndMessages(subject: "Pricing page copy").messages.count == 3)
        let kept = summary(of: pricing.thread, covering: pricing.messages)
        #expect(try SummaryStore(database).keep(kept, startedFrom: pricing.messages), "started from the messages it reads")

        try mail.apply(MailboxChanges(
            accountID: account.id, mailboxID: trash.id, upserted: [], removedRemoteUIDs: ["t1"],
            cursor: "t2", resyncGeneration: nil, finishesResync: false))
        #expect(try SummaryStore(database).summary(of: pricing.thread) == kept)
        try save([incoming("3", "<three@example.test>", replyingTo: "<two@example.test>", from: hana, minutes: 60)])
        #expect(try SummaryStore(database).summary(of: pricing.thread) == nil)
    }

    /// Moving the thread's messages between mailboxes changes nothing the summary read.
    @Test func archivingLeavesIt() throws {
        let archive = Mailbox(id: UUID(), accountID: account.id, name: "Archive", role: .archive, providerID: "Archive", unreadCount: 0)
        try mail.saveMailboxes([inbox, archive], for: account.id)
        let pricing = try pricingThread()
        let kept = try keep(pricing)
        try mail.apply(MailboxChanges(
            accountID: account.id, mailboxID: inbox.id, upserted: [], removedRemoteUIDs: ["1", "2"],
            cursor: "c2", resyncGeneration: nil, finishesResync: false))
        try mail.apply(MailStoreTests.changes(account, archive, [
            incoming("a1", "<one@example.test>", from: hana, minutes: 0),
            incoming("a2", "<two@example.test>", replyingTo: "<one@example.test>", from: luka, minutes: 30),
        ], cursor: "a"))
        try mail.removeOrphanedMessages(account: account.id)
        #expect(try threadAndMessages(subject: "Pricing page copy").messages == pricing.messages)
        #expect(try SummaryStore(database).summary(of: pricing.thread) == kept)
    }

    /// RF-S-3: a summary started from five messages isn't kept once a sixth has arrived.
    @Test func messageArrivingMidRunIsNotKept() throws {
        try save((1...5).map { n in
            incoming("\(n)", "<m\(n)@example.test>", replyingTo: n == 1 ? nil : "<m\(n - 1)@example.test>", from: n % 2 == 0 ? luka : hana, minutes: Double(n))
        })
        let pricing = try threadAndMessages(subject: "Pricing page copy")
        #expect(pricing.messages.count == 5)
        let made = summary(of: pricing.thread, covering: pricing.messages)

        try save([incoming("6", "<m6@example.test>", replyingTo: "<m5@example.test>", from: hana, minutes: 6)])

        #expect(try SummaryStore(database).keep(made, startedFrom: pricing.messages) == false)
        #expect(try SummaryStore(database).summary(of: pricing.thread) == nil)
        #expect(try summaryRows() == 0)
    }

    /// Final review I2: a message the summary leaves out (a draft, or one only in Trash or Junk)
    /// changes nothing it read. The reply you start from a summary leaves its card in place.
    @Test(arguments: [Mailbox.Role.drafts, .trash, .junk]) func messageItLeavesOutLeavesIt(role: Mailbox.Role) throws {
        let mailbox = Mailbox(id: UUID(), accountID: account.id, name: "\(role)", role: role, providerID: "\(role)", unreadCount: 0)
        try mail.saveMailboxes([inbox, mailbox], for: account.id)
        let pricing = try pricingThread()
        let kept = try keep(pricing)
        try mail.apply(MailStoreTests.changes(
            account, mailbox, [incoming("x1", "<left-out@example.test>", replyingTo: "<two@example.test>", from: hana, minutes: 45)], cursor: "x"))
        #expect(try threadAndMessages(subject: "Pricing page copy").messages.count == 3, "it joined the thread")
        #expect(try SummaryStore(database).summary(of: pricing.thread) == kept)
    }

    /// Final review I2: a draft saved while the model works doesn't stop the summary being kept.
    @Test func draftArrivingMidRunIsStillKept() throws {
        let drafts = Mailbox(id: UUID(), accountID: account.id, name: "Drafts", role: .drafts, providerID: "Drafts", unreadCount: 0)
        try mail.saveMailboxes([inbox, drafts], for: account.id)
        let pricing = try pricingThread()
        let made = summary(of: pricing.thread, covering: pricing.messages)
        let nina = EmailAddress(name: "Nina Kralj", address: account.address)
        try mail.apply(MailStoreTests.changes(
            account, drafts, [incoming("d1", "<reply@example.test>", replyingTo: "<two@example.test>", from: nina, minutes: 45)], cursor: "d"))
        #expect(try SummaryStore(database).keep(made, startedFrom: pricing.messages))
        #expect(try SummaryStore(database).summary(of: pricing.thread) == made)
    }

    /// Final review I4: what tells the summary controller whether to read a thread again. It
    /// changes with the thread's messages, the mailboxes they are in and their stored text, and
    /// not with anything in another thread.
    @Test func readingKeyFollowsTheThread() throws {
        let archive = Mailbox(id: UUID(), accountID: account.id, name: "Archive", role: .archive, providerID: "Archive", unreadCount: 0)
        try mail.saveMailboxes([inbox, archive], for: account.id)
        let pricing = try pricingThread()
        let store = SummaryStore(database)
        let first = try #require(try store.readingKey(of: pricing.thread))
        #expect(try store.readingKey(of: pricing.thread) == first)
        #expect(try store.readingKey(of: UUID()) == nil)

        try save([incoming("9", "<lunch@example.test>", from: luka, minutes: 90)])
        #expect(try store.readingKey(of: pricing.thread) == first, "another thread")

        let one = try #require(try mail.snapshot().messages.first { $0.messageIDHeader == "<one@example.test>" })
        try mail.saveBody(MessageBody(id: UUID(), messageID: one.id, plainText: "The Limits section needs a rewrite.", sanitizedHTML: nil))
        let withText = try #require(try store.readingKey(of: pricing.thread))
        #expect(withText != first, "a text stored")

        try mail.apply(MailStoreTests.changes(account, archive, [incoming("a1", "<one@example.test>", from: hana, minutes: 0)], cursor: "a"))
        let archived = try #require(try store.readingKey(of: pricing.thread))
        #expect(archived != withText, "a copy in another mailbox")

        try save([incoming("3", "<three@example.test>", replyingTo: "<two@example.test>", from: hana, minutes: 60)])
        #expect(try store.readingKey(of: pricing.thread) != archived, "a message joined")
    }

    @Test func threadThatIsGoneIsNotKept() throws {
        let made = summary(of: UUID(), covering: [UUID()])
        #expect(try SummaryStore(database).keep(made, startedFrom: Set(made.messageIDs)) == false)
        #expect(try summaryRows() == 0)
    }

    @Test func hiddenIsKept() throws {
        let pricing = try pricingThread()
        try keep(pricing)
        let store = SummaryStore(database)
        try store.setHidden(true, for: pricing.thread)
        #expect(try store.summary(of: pricing.thread)?.isHidden == true)
        try store.setHidden(false, for: pricing.thread)
        #expect(try store.summary(of: pricing.thread)?.isHidden == false)
        try store.setHidden(true, for: UUID())
        #expect(try summaryRows() == 1)
    }

    /// A summary is never passed on (spec section 15): keeping one leaves the search index as it was.
    @Test func searchIndexUnchanged() throws {
        let pricing = try pricingThread()
        let first = try #require(try mail.snapshot().messages.first { $0.messageIDHeader == "<one@example.test>" })
        try mail.saveBody(MessageBody(id: UUID(), messageID: first.id, plainText: "The Limits section needs a rewrite.", sanitizedHTML: nil))
        let before = try searchRows()
        try keep(pricing)
        try SummaryStore(database).setHidden(true, for: pricing.thread)
        #expect(try searchRows() == before)
        let matches = try database.writer.read { db in
            try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM message_search WHERE message_search MATCH 'Wednesday'")
        }
        #expect(matches == 0)
    }

    private func remove(uid: String) throws {
        try mail.apply(MailboxChanges(
            accountID: account.id, mailboxID: inbox.id, upserted: [], removedRemoteUIDs: [uid],
            cursor: "c2", resyncGeneration: nil, finishesResync: false))
        try mail.removeOrphanedMessages(account: account.id)
    }

    private func summaryRows() throws -> Int {
        try database.writer.read { db in try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM thread_summary") ?? 0 }
    }

    private func searchRows() throws -> [[String]] {
        try database.writer.read { db in
            try Row.fetchAll(db, sql: "SELECT rowid, subject, sender, body FROM message_search ORDER BY rowid").map { row in
                ["\(row[0] as Int64)", row[1] as String, row[2] as String, row[3] as String]
            }
        }
    }
}
