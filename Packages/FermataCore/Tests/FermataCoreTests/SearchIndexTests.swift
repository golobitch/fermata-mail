import Foundation
import GRDB
import Testing
@testable import FermataCore

/// Task 1.7: full-text search over subject, sender and body, offline.
struct SearchIndexTests {
    private let database: AppDatabase
    private let store: MailStore
    private let account = MailStoreTests.account()

    init() throws {
        database = try AppDatabase.inMemory()
        store = MailStore(database)
        let inbox = MailStoreTests.inbox(account)
        try store.save(account)
        try store.saveMailboxes([inbox], for: account.id)
        try store.apply(MailboxChanges(
            accountID: account.id, mailboxID: inbox.id,
            upserted: [
                Self.message("1", subject: "Q1 roadmap review", from: "Ana Novak", "ana@example.test", daysAgo: 1),
                Self.message("2", subject: "Weekend on the Soča", from: "Marko Horvat", "marko@example.test", daysAgo: 2),
                Self.message("3", subject: "Soca valley photos", from: "Eva Petek", "eva@example.test", daysAgo: 3),
            ],
            removedRemoteUIDs: [], cursor: "c", resyncGeneration: nil, finishesResync: false))
    }

    static func message(_ uid: String, subject: String, from name: String, _ address: String, daysAgo: Double) -> IncomingMessage {
        var message = MailStoreTests.incoming(uid, header: "<\(uid)@example.test>")
        message.subject = subject
        message.from = EmailAddress(name: name, address: address)
        message.date = MailStoreTests.now.addingTimeInterval(-daysAgo * 86_400)
        return message
    }

    private func subjects(_ text: String) throws -> [String] {
        let messages = try store.snapshot().messages
        return try store.search(text).compactMap { id in messages.first { $0.id == id }?.subject }
    }

    @Test func findsBySubjectWord() throws {
        #expect(try subjects("roadmap") == ["Q1 roadmap review"])
    }

    @Test func findsBySenderNameAndAddress() throws {
        #expect(try subjects("Novak") == ["Q1 roadmap review"])
        #expect(try subjects("marko@example.test") == ["Weekend on the Soča"])
    }

    @Test func findsBodyWordsOnceTheBodyIsSaved() throws {
        #expect(try subjects("ferata").isEmpty)
        let message = try #require(try store.snapshot().messages.first { $0.subject == "Q1 roadmap review" })
        try store.saveBody(MessageBody(id: UUID(), messageID: message.id, plainText: "Let's climb the ferata on Saturday.", sanitizedHTML: nil))
        #expect(try subjects("ferata") == ["Q1 roadmap review"])
    }

    @Test func ignoresDiacritics() throws {
        let both: Set = ["Weekend on the Soča", "Soca valley photos"]
        #expect(try Set(subjects("soca")) == both)
        #expect(try Set(subjects("Soča")) == both)
    }

    @Test func matchesAPrefixOfTheLastWord() throws {
        #expect(try subjects("roadm") == ["Q1 roadmap review"])
        #expect(try subjects("q1 rev") == ["Q1 roadmap review"])
    }

    @Test func blankQueryFindsNothing() throws {
        #expect(try store.search("").isEmpty)
        #expect(try store.search("   \n").isEmpty)
    }

    @Test func removedMessageLeavesTheIndex() throws {
        try store.deleteAccount(account.id)
        #expect(try store.search("roadmap").isEmpty)
        let rows = try database.writer.read { db in try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM message_search") }
        #expect(rows == 0)
    }

    /// RF1-4's subjects: each holds one search text below, as written.
    static let literalSubjects: [String: String] = [
        "AND": "Meeting AND lunch",
        "OR x": "Tea OR x coffee",
        "NOT x": "Do NOT x-ray it",
        "a-b": "Plan a-b",
        "(x": "Draft (x version",
        "subject:x": "subject:x review",
        #""unclosed"#: #"Say "unclosed quote"#,
    ]

    /// RF1-4: whatever the person types is searched literally, never parsed as FTS5 syntax: each
    /// text finds the message whose subject contains it (task 2.0e). Text with no letter or
    /// digit finds nothing (a phase 1 ruling). Nothing raises an error.
    @Test(arguments: [#"""#, "AND", "OR x", "NOT x", "a-b", "*", "(x", "subject:x", #""unclosed"#])
    func queryOperatorsAreTakenLiterally(_ text: String) throws {
        let inbox = try #require(try store.snapshot().mailboxes.first)
        try store.apply(MailboxChanges(
            accountID: account.id, mailboxID: inbox.id,
            upserted: Self.literalSubjects.values.enumerated().map {
                Self.message("lit-\($0.offset)", subject: $0.element, from: "Lit Eral", "lit@example.test", daysAgo: 4)
            },
            removedRemoteUIDs: [], cursor: "c2", resyncGeneration: nil, finishesResync: false))

        let found = try subjects(text)

        if let subject = Self.literalSubjects[text] {
            #expect(found.contains(subject))
        } else {
            #expect(found.isEmpty)
        }
    }
}
