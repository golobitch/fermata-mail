import Foundation
import GRDB
import Testing
@testable import FermataCore

/// Dark mode, DM1 (RF-DM-5): the body report reads the owner's store, which a Debug build shares
/// with the release app. It must never migrate it or write to it, or builds of other branches
/// would refuse it.
struct BodyReportQueriesTests {
    static let ana = EmailAddress(name: "Ana Novak", address: "ana@example.test")
    static let noName = EmailAddress(name: nil, address: "orders@example.test")
    static let luka = EmailAddress(name: "Luka Zupan", address: "luka@example.test")

    /// Ana's HTML mail and the plain-text order sit in the file; Luka's message, not downloaded
    /// yet, is written last, so in `leftWithALog` it is only in the write-ahead log.
    static let expected: Set<BodyReportRow> = [
        BodyReportRow(from: ana, body: .html("<p>Thursday works.</p>")),
        BodyReportRow(from: noName, body: .plainText),
        BodyReportRow(from: luka, body: .notDownloaded),
    ]

    @Test(arguments: OlderStore.Shape.allCases)
    func readsWithoutMigratingOrWriting(_ shape: OlderStore.Shape) throws {
        let store = try OlderStore(shape)
        defer { store.remove() }
        let before = try store.files()

        let rows = try BodyReportQueries(AppDatabase.openReadOnly(at: store.url)).withRows { Set($0) }

        #expect(rows == Self.expected)
        #expect(try store.files() == before, "the same files, byte for byte: nothing written, no log or index added")
        let again = try AppDatabase.openReadOnly(at: store.url)
        let applied = try again.writer.read { db in try String.fetchAll(db, sql: "SELECT identifier FROM grdb_migrations ORDER BY rowid") }
        #expect(applied == OlderStore.migrations)
        #expect(try store.files() == before)
    }

    @Test func openReadOnlyRefusesWrites() throws {
        let store = try OlderStore(.closedCleanly)
        defer { store.remove() }
        let before = try store.files()

        let database = try AppDatabase.openReadOnly(at: store.url)
        #expect(throws: DatabaseError.self) {
            try database.writer.write { db in try db.execute(sql: "DELETE FROM message") }
        }
        #expect(try store.files() == before)

        let missing = store.folder.appending(path: "missing.sqlite")
        #expect(throws: (any Error).self) { try AppDatabase.openReadOnly(at: missing) }
        #expect(!FileManager.default.fileExists(atPath: missing.path), "a store that isn't there is never created")
    }

    /// The copy holds the owner's whole mailbox, so it goes when the database does.
    @Test func copyGoesWithTheDatabase() throws {
        let store = try OlderStore(.leftWithALog)
        let copies = try CopiesFolder()
        defer { store.remove(); copies.remove() }

        var database: AppDatabase? = try AppDatabase.openReadOnly(at: store.url, copyingInto: copies.url)
        #expect(try copies.left().count == 1, "the copy, in a folder of its own")
        #expect(try BodyReportQueries(#require(database)).withRows { Set($0) } == Self.expected)

        database = nil
        #expect(try copies.left().isEmpty)
    }

    /// It goes too when the open fails, or the read does and the body report exits with an error.
    @Test func copyGoesWhenTheOpenOrTheReadFails() throws {
        let copies = try CopiesFolder()
        defer { copies.remove() }
        let missing = copies.sources.appending(path: "missing.sqlite")
        let notADatabase = copies.sources.appending(path: "notes.sqlite")
        try Data("Not a database.".utf8).write(to: notADatabase)
        let notAStore = copies.sources.appending(path: "other.sqlite")
        let pool = try DatabasePool(path: notAStore.path)
        try pool.write { db in try db.execute(sql: "CREATE TABLE note (text TEXT)") }
        try pool.close()

        for source in [missing, notADatabase, notAStore] {
            #expect(throws: (any Error).self, "\(source.lastPathComponent)") {
                let database = try AppDatabase.openReadOnly(at: source, copyingInto: copies.url)
                _ = try BodyReportQueries(database).withRows { Array($0) }
            }
            #expect(try copies.left().isEmpty, "\(source.lastPathComponent)")
        }
    }

    /// The fixture set's messages, held in memory, read as the store query reads them.
    @Test func rowForAMessageInMemory() {
        let id = UUID()
        #expect(BodyReportRow(from: Self.ana, stored: nil).body == .notDownloaded)
        #expect(BodyReportRow(from: Self.ana, stored: MessageBody(id: UUID(), messageID: id, plainText: "Hi", sanitizedHTML: nil)).body
                == .plainText)
        #expect(BodyReportRow(from: Self.ana, stored: MessageBody(id: UUID(), messageID: id, plainText: "Hi", sanitizedHTML: "<p>Hi</p>")).body
                == .html("<p>Hi</p>"))
    }
}

/// A folder for one test's read-only copies, apart from every other test's, and one beside it for
/// the files they are copied from.
struct CopiesFolder {
    let folder: URL
    var url: URL { folder.appending(path: "copies", directoryHint: .isDirectory) }
    var sources: URL { folder.appending(path: "sources", directoryHint: .isDirectory) }

    init() throws {
        folder = FileManager.default.temporaryDirectory.appending(path: "fermata-copies-\(UUID())", directoryHint: .isDirectory)
        for url in [url, sources] { try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true) }
    }

    /// What is still in the copies folder.
    func left() throws -> [String] {
        try FileManager.default.contentsOfDirectory(atPath: url.path)
    }

    func remove() {
        try? FileManager.default.removeItem(at: folder)
    }
}

/// A store an older build wrote: migrated only as far as "v1-search", in a folder of its own.
struct OlderStore {
    enum Shape: CaseIterable, CustomTestStringConvertible {
        /// Closed cleanly: the main file alone, with no `-wal` or `-shm` beside it.
        case closedCleanly
        /// Left with a write-ahead log holding the last write, as after a crash.
        case leftWithALog

        var testDescription: String { self == .closedCleanly ? "closed cleanly" : "left with a log" }
    }

    static let migrations = ["v1", "v1-search"]

    let folder: URL
    var url: URL { folder.appending(path: "fermata.sqlite") }

    init(_ shape: Shape) throws {
        folder = FileManager.default.temporaryDirectory.appending(path: "fermata-older-\(UUID())", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let writing = shape == .closedCleanly ? folder : folder.appending(path: "writer", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: writing, withIntermediateDirectories: true)
        let path = writing.appending(path: "fermata.sqlite").path
        var configuration = Configuration()
        configuration.prepareDatabase { db in try db.execute(sql: "PRAGMA wal_autocheckpoint = 0") }
        let pool = try DatabasePool(path: path, configuration: configuration)
        try AppDatabase.migrator.migrate(pool, upTo: Self.migrations.last!)
        let (account, thread) = (UUID(), UUID())
        try pool.write { db in
            try db.execute(
                sql: """
                    INSERT INTO account (id, provider, service_name, display_name, address, color_hex, syncs_mail,
                        syncs_calendar, sync_status) VALUES (?, 'iCloud', 'iCloud', 'Personal', 'you@example.test', 'F09A1A', 1, 0, 'ok')
                    """,
                arguments: [account])
            try db.execute(
                sql: "INSERT INTO thread (id, account_id, subject, last_message_at) VALUES (?, ?, 'Spring work', ?)",
                arguments: [thread, account, Date()])
            try Self.insert(db, from: BodyReportQueriesTests.ana, html: "<p>Thursday works.</p>", account, thread)
            try Self.insert(db, from: BodyReportQueriesTests.noName, plainText: "Order 41 is on its way.", account, thread)
        }
        try pool.writeWithoutTransaction { db in try db.execute(sql: "PRAGMA wal_checkpoint(TRUNCATE)") }
        try pool.write { db in try Self.insert(db, from: BodyReportQueriesTests.luka, account, thread) }
        switch shape {
        case .closedCleanly:
            try pool.writeWithoutTransaction { db in try db.execute(sql: "PRAGMA wal_checkpoint(TRUNCATE)") }
            try pool.close()
            for suffix in ["-wal", "-shm"] { try? FileManager.default.removeItem(atPath: path + suffix) }
        case .leftWithALog:
            // Copied while the writer still holds the last write in its log, then the writer goes.
            try FileManager.default.copyItem(atPath: path, toPath: url.path)
            try FileManager.default.copyItem(atPath: path + "-wal", toPath: url.path + "-wal")
            try pool.close()
            try FileManager.default.removeItem(at: writing)
        }
    }

    /// Every file in the folder, by name, with its bytes.
    func files() throws -> [String: Data] {
        var files: [String: Data] = [:]
        for name in try FileManager.default.contentsOfDirectory(atPath: folder.path) {
            files[name] = try Data(contentsOf: folder.appending(path: name))
        }
        return files
    }

    func remove() {
        try? FileManager.default.removeItem(at: folder)
    }

    private static func insert(
        _ db: Database, from: EmailAddress, plainText: String? = nil, html: String? = nil, _ account: UUID, _ thread: UUID
    ) throws {
        let message = UUID()
        let sender = String(decoding: try JSONEncoder().encode(from), as: UTF8.self)
        try db.execute(
            sql: """
                INSERT INTO message (id, account_id, thread_id, provider_id, from_address, to_addresses, cc_addresses,
                    subject, snippet, date, is_read, is_flagged) VALUES (?, ?, ?, ?, ?, '[]', '[]', 'Spring work', '', ?, 0, 0)
                """,
            arguments: [message, account, thread, message.uuidString, sender, Date()])
        if plainText != nil || html != nil {
            try db.execute(
                sql: "INSERT INTO message_body (id, message_id, plain_text, sanitized_html) VALUES (?, ?, ?, ?)",
                arguments: [UUID(), message, plainText, html])
        }
    }
}
