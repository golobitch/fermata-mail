import FermataCore
import FermataFixtures
import Foundation
import Testing
@testable import FermataScreens

/// Invented mail in a store, as a sync would leave it, for the summary tests (S6). The account is
/// the summary fixtures' own, so their threads read "You" where they should.
struct SummaryTestMail {
    let database: AppDatabase
    let store: MailStore
    let account: Account
    let inbox: Mailbox
    let sent: Mailbox
    let drafts: Mailbox
    let trash: Mailbox

    static let hana = EmailAddress(name: "Hana Kos", address: "hana.kos@work.example")
    static let luka = EmailAddress(name: "Luka Zupan", address: "luka.zupan@work.example")
    static let start = Date(timeIntervalSince1970: 1_796_000_000)

    /// One message of a thread: who wrote it and its text, or nil while its text isn't stored.
    struct Item {
        let from: EmailAddress
        let text: String?
    }

    /// A thread in the store: its ID and its messages, oldest first.
    struct Thread {
        let id: MailThread.ID
        let messages: [Message.ID]
        var latest: Message.ID { messages.last! }
    }

    /// The database file, when the mail is kept on disk.
    let file: URL?

    /// In memory, or with `onDisk` in a file of its own, so a test can read it with a second
    /// connection.
    init(onDisk: Bool = false) throws {
        if onDisk {
            let folder = FileManager.default.temporaryDirectory.appending(path: "fermata-summary-tests-\(UUID())", directoryHint: .isDirectory)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let file = folder.appending(path: "fermata.sqlite")
            self.file = file
            database = try AppDatabase.open(at: file)
        } else {
            file = nil
            database = try AppDatabase.inMemory()
        }
        store = MailStore(self.database)
        var account = Account(id: UUID(), provider: .iCloud, serviceName: "iCloud", displayName: "Work",
                              address: "you@work.example", colorHex: "#3B6FE0", syncsMail: true, syncsCalendar: false)
        account.senderName = "Nina Kralj"
        self.account = account
        inbox = Mailbox(id: UUID(), accountID: account.id, name: "INBOX", role: .inbox, providerID: "INBOX", unreadCount: 0)
        sent = Mailbox(id: UUID(), accountID: account.id, name: "Sent", role: .sent, providerID: "Sent", unreadCount: 0)
        drafts = Mailbox(id: UUID(), accountID: account.id, name: "Drafts", role: .drafts, providerID: "Drafts", unreadCount: 0)
        trash = Mailbox(id: UUID(), accountID: account.id, name: "Trash", role: .trash, providerID: "Trash", unreadCount: 0)
        try store.save(account)
        try store.saveMailboxes([inbox, sent, drafts, trash], for: account.id)
    }

    /// The same mail opened again, as after a relaunch.
    func reopened() throws -> SummaryTestMail {
        SummaryTestMail(reopening: self)
    }

    private init(reopening mail: SummaryTestMail) {
        file = mail.file
        database = mail.database
        store = MailStore(mail.database)
        account = mail.account
        inbox = mail.inbox
        sent = mail.sent
        drafts = mail.drafts
        trash = mail.trash
    }

    var summaries: SummaryStore { SummaryStore(database) }

    /// A thread of replies, each an hour after the one before.
    @discardableResult
    func thread(_ subject: String, _ items: [Item]) throws -> Thread {
        var thread: Thread?
        for item in items {
            thread = try add(item, to: thread, subject: subject)
        }
        return try #require(thread)
    }

    /// One more message in the thread, as a sync brings it: in Sent if it is yours, otherwise in
    /// the inbox, unless `mailbox` says where (a reply you started, saved to Drafts).
    @discardableResult
    func add(_ item: Item, to thread: Thread?, subject: String, in mailbox: Mailbox? = nil) throws -> Thread {
        let uid = UUID().uuidString
        let parent = try thread.map { try header(of: $0.latest) }
        let isOwn = item.from.address == account.address
        let incoming = IncomingMessage(
            remoteUID: uid, messageIDHeader: "<\(uid)@work.example>", inReplyTo: parent, references: parent.map { [$0] } ?? [],
            providerThreadID: nil, from: item.from, to: [EmailAddress(name: nil, address: account.address)], cc: [],
            subject: thread == nil ? subject : "Re: \(subject)", snippet: "",
            date: Self.start.addingTimeInterval(Double(thread?.messages.count ?? 0) * 3_600), isRead: true, isFlagged: false,
            listUnsubscribe: nil, listUnsubscribePost: nil, listID: nil, authentication: nil)
        let mailbox = mailbox ?? (isOwn ? sent : inbox)
        try store.apply(MailboxChanges(accountID: account.id, mailboxID: mailbox.id, upserted: [incoming], removedRemoteUIDs: [],
                                       cursor: uid, resyncGeneration: nil, finishesResync: false))
        let message = try #require(try store.snapshot().messages.first { $0.providerID == uid })
        if let text = item.text {
            try store.saveBody(MessageBody(id: UUID(), messageID: message.id, plainText: text, sanitizedHTML: nil))
        }
        return Thread(id: message.threadID, messages: (thread?.messages ?? []) + [message.id])
    }

    /// Moves an inbox message to Trash, as a sync sees it: a copy in Trash, then none in the inbox.
    /// The row, and its place in the thread, stay.
    func trash(_ message: Message.ID) throws {
        let stored = try #require(try store.snapshot().messages.first { $0.id == message })
        let uid = UUID().uuidString
        let copy = IncomingMessage(
            remoteUID: uid, messageIDHeader: stored.messageIDHeader, inReplyTo: nil, references: [],
            providerThreadID: nil, from: stored.from, to: stored.to, cc: [], subject: stored.subject, snippet: "",
            date: stored.date, isRead: true, isFlagged: false,
            listUnsubscribe: nil, listUnsubscribePost: nil, listID: nil, authentication: nil)
        try store.apply(MailboxChanges(accountID: account.id, mailboxID: trash.id, upserted: [copy], removedRemoteUIDs: [],
                                       cursor: uid, resyncGeneration: nil, finishesResync: false))
        try store.apply(MailboxChanges(accountID: account.id, mailboxID: inbox.id, upserted: [], removedRemoteUIDs: [stored.providerID],
                                       cursor: uid, resyncGeneration: nil, finishesResync: false))
        #expect(try store.snapshot().messages.first { $0.id == message }?.mailboxIDs == [trash.id])
    }

    /// Stores the text of a message that had none.
    func storeText(_ text: String, of message: Message.ID) throws {
        try store.saveBody(MessageBody(id: UUID(), messageID: message, plainText: text, sanitizedHTML: nil))
    }

    /// One of the summary fixtures' threads (the Slovenian one, the hostile email), copied in.
    @discardableResult
    func fixtureThread(_ id: MailThread.ID) throws -> Thread {
        let bodies = Dictionary(SummaryFixtures.bodies.map { ($0.messageID, $0.plainText) }, uniquingKeysWith: { first, _ in first })
        let messages = SummaryFixtures.messages.filter { $0.threadID == id }.sorted { $0.date < $1.date }
        let subject = try #require(SummaryFixtures.threads.first { $0.id == id }).subject
        return try thread(subject, messages.map { Item(from: $0.from, text: bodies[$0.id] ?? nil) })
    }

    private func header(of message: Message.ID) throws -> String {
        try #require(try store.snapshot().messages.first { $0.id == message }).messageIDHeader
    }

    /// English prose of exactly `count` words, as NaturalLanguage counts them. Each `seed` starts
    /// it at another word, so two messages never repeat each other's paragraph.
    static func words(_ count: Int, seed: Int = 0) -> String {
        let sentence = "the pricing page copy needs one more pass before we publish it on thursday so please read the limits section again"
        let words = sentence.split(separator: " ")
        var text: [Substring] = []
        while text.count < count { text.append(words[(text.count + seed) % words.count]) }
        return text.joined(separator: " ")
    }
}

extension SummaryTestMail.Item {
    static func from(_ who: EmailAddress, _ text: String?) -> Self { Self(from: who, text: text) }
}
