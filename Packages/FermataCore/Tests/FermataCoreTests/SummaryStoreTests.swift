import Foundation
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
}
