import Foundation
import Testing
@testable import FermataCore

/// Task 1.6: IMAP mail threads by Message-ID, In-Reply-To and References, never by subject.
struct ThreadingTests {
    private let store: MailStore
    private let account = MailStoreTests.account("Personal")
    private let inbox: Mailbox

    init() throws {
        store = MailStore(try AppDatabase.inMemory())
        inbox = MailStoreTests.inbox(account)
        try store.save(account)
        try store.saveMailboxes([inbox], for: account.id)
    }

    static func mail(_ header: String, subject: String = "Plan", day: Double, inReplyTo: String? = nil, references: [String] = []) -> IncomingMessage {
        var message = MailStoreTests.incoming("uid-\(header)", header: header)
        message.subject = subject
        message.inReplyTo = inReplyTo
        message.references = references
        message.date = MailStoreTests.now.addingTimeInterval(day * 86_400)
        return message
    }

    private func add(_ messages: IncomingMessage..., to account: Account? = nil, mailbox: Mailbox? = nil) throws {
        let account = account ?? self.account
        try store.apply(MailboxChanges(
            accountID: account.id, mailboxID: (mailbox ?? inbox).id, upserted: messages, removedRemoteUIDs: [],
            cursor: "c", resyncGeneration: nil, finishesResync: false))
    }

    private func thread(of header: String) throws -> UUID? {
        try store.snapshot().messages.first { $0.messageIDHeader == header }?.threadID
    }

    @Test func replyJoinsItsParentsThread() throws {
        try add(Self.mail("<p@x>", day: 0))
        try add(Self.mail("<r@x>", subject: "Re: Plan", day: 1, inReplyTo: "<p@x>", references: ["<p@x>"]))
        #expect(try thread(of: "<r@x>") == thread(of: "<p@x>"))
        #expect(try store.snapshot().threads.count == 1)
    }

    @Test func childArrivingBeforeParentStillJoins() throws {
        try add(Self.mail("<r@x>", subject: "Re: Plan", day: 1, references: ["<p@x>"]))
        try add(Self.mail("<p@x>", day: 0))
        #expect(try thread(of: "<r@x>") == thread(of: "<p@x>"))
        #expect(try store.snapshot().threads.count == 1)
    }

    @Test func siblingsOfAMissingParentShareAThread() throws {
        try add(Self.mail("<a@x>", subject: "Re: Plan", day: 1, references: ["<gone@x>"]))
        try add(Self.mail("<b@x>", subject: "Re: Plan", day: 2, references: ["<gone@x>"]))
        #expect(try thread(of: "<a@x>") == thread(of: "<b@x>"))
    }

    @Test func aMessageThatBridgesTwoThreadsMergesThem() throws {
        try add(Self.mail("<a@x>", subject: "First", day: 0))
        try add(Self.mail("<b@x>", subject: "Second", day: 1))
        let oldest = try thread(of: "<a@x>")
        try add(Self.mail("<c@x>", subject: "Both", day: 2, references: ["<a@x>", "<b@x>"]))
        let snapshot = try store.snapshot()
        #expect(snapshot.threads.map(\.id) == [oldest].compactMap { $0 })
        #expect(snapshot.messages.allSatisfy { $0.threadID == oldest })
    }

    @Test func sameSubjectWithoutReferencesStaysApart() throws {
        try add(Self.mail("<one@x>", subject: "Lunch?", day: 0), Self.mail("<two@x>", subject: "Lunch?", day: 1))
        #expect(try thread(of: "<one@x>") != thread(of: "<two@x>"))
    }

    @Test func threadsNeverCrossAccounts() throws {
        let work = MailStoreTests.account("Work")
        let workInbox = MailStoreTests.inbox(work)
        try store.save(work)
        try store.saveMailboxes([workInbox], for: work.id)
        try add(Self.mail("<p@x>", day: 0))
        try add(Self.mail("<r@x>", day: 1, inReplyTo: "<p@x>", references: ["<p@x>"]), to: work, mailbox: workInbox)
        #expect(try thread(of: "<r@x>") != thread(of: "<p@x>"))
    }

    @Test func threadKeepsRootSubjectAndLatestDate() throws {
        try add(Self.mail("<r@x>", subject: "Re: Plan", day: 2, references: ["<p@x>"]))
        try add(Self.mail("<p@x>", subject: "Plan", day: 0))
        let thread = try #require(try store.snapshot().threads.first)
        #expect(thread.subject == "Plan")
        #expect(thread.lastMessageAt == MailStoreTests.now.addingTimeInterval(2 * 86_400))
    }
}

/// Task 1.5: a flag change reaches only a copy the store knows; an unknown UID adds nothing.
struct FlagChangeTests {
    @Test func flagChangesTouchOnlyKnownCopies() throws {
        let store = MailStore(try AppDatabase.inMemory())
        let account = MailStoreTests.account()
        let inbox = MailStoreTests.inbox(account)
        try store.save(account)
        try store.saveMailboxes([inbox], for: account.id)
        try store.apply(MailboxChanges(
            accountID: account.id, mailboxID: inbox.id, upserted: [MailStoreTests.incoming("7-1", header: "<a@x>")],
            removedRemoteUIDs: [], cursor: "c1", resyncGeneration: nil, finishesResync: false))

        try store.apply(MailboxChanges(
            accountID: account.id, mailboxID: inbox.id, upserted: [], removedRemoteUIDs: [],
            flagChanges: [FlagChange(remoteUID: "7-1", isRead: true, isFlagged: false),
                          FlagChange(remoteUID: "7-99", isRead: true, isFlagged: true)],
            cursor: "c2", resyncGeneration: nil, finishesResync: false))

        let messages = try store.snapshot().messages
        #expect(messages.count == 1)
        #expect(messages.first?.isRead == true)
        #expect(messages.first?.isFlagged == false)
    }
}
