import Foundation
import GRDB
import Testing
@testable import FermataCore

/// Task 1.1: the schema, its rules for Fermata-only state, and safety against a newer build's file.
struct StoreMigrationTests {
    static let tables = [
        "account", "mailbox", "thread", "message", "message_mailbox", "message_reference",
        "message_body", "attachment", "sync_state", "snooze", "thread_summary",
    ]

    @Test func migratesFromEmpty() throws {
        let database = try AppDatabase.inMemory()
        let names = try database.writer.read { db in
            try String.fetchAll(db, sql: "SELECT name FROM sqlite_master WHERE type = 'table'")
        }
        #expect(Set(Self.tables).isSubset(of: Set(names)))
    }

    @Test func migratingTwiceIsANoOp() throws {
        let url = Self.temporaryFile()
        defer { Self.remove(url) }
        try AppDatabase.open(at: url).close()
        let again = try AppDatabase.open(at: url)
        defer { try? again.close() }
        let applied = try again.writer.read { db in try String.fetchAll(db, sql: "SELECT identifier FROM grdb_migrations") }
        #expect(applied == AppDatabase.migrator.migrations)
    }

    @Test func fermataOnlyTablesHaveUUIDKeyAndModifiedAt() throws {
        let database = try AppDatabase.inMemory()
        try database.writer.read { db in
            for table in AppDatabase.fermataOnlyTables {
                let columns = try Row.fetchAll(db, sql: "PRAGMA table_info(\(table))")
                #expect(Self.keyColumns(columns) == ["id"], "\(table)")
                #expect(Self.type(of: "id", in: columns) == "BLOB", "\(table)")
                let modified = columns.first { ($0["name"] as String) == "modified_at" }
                #expect(modified.map { ($0["notnull"] as Int) == 1 } == true, "\(table) needs a NOT NULL modified_at")
            }
        }
    }

    @Test func everyEntityTableHasAUUIDKey() throws {
        let database = try AppDatabase.inMemory()
        try database.writer.read { db in
            for table in Self.tables where !["message_mailbox", "message_reference"].contains(table) {
                let columns = try Row.fetchAll(db, sql: "PRAGMA table_info(\(table))")
                #expect(Self.keyColumns(columns) == ["id"], "\(table)")
                #expect(Self.type(of: "id", in: columns) == "BLOB", "\(table)")
            }
        }
    }

    /// Summaries (spec section 15): the cache is derived from the mail, so it is not Fermata-only
    /// state and has nothing for a sync to compare.
    @Test func summaryCacheIsNotFermataOnly() throws {
        #expect(!AppDatabase.fermataOnlyTables.contains("thread_summary"))
        let database = try AppDatabase.inMemory()
        let columns = try database.writer.read { db in try Row.fetchAll(db, sql: "PRAGMA table_info(thread_summary)") }
        #expect(!columns.isEmpty)
        #expect(!columns.contains { ($0["name"] as String) == "modified_at" })
    }

    /// One summary per thread, deleted with it.
    @Test func summaryCacheBelongsToItsThread() throws {
        let database = try AppDatabase.inMemory()
        try database.writer.read { db in
            let keys = try Row.fetchAll(db, sql: "PRAGMA foreign_key_list(thread_summary)")
            #expect(keys.count == 1)
            #expect(keys.first.map { $0["table"] as String } == "thread")
            #expect(keys.first.map { $0["from"] as String } == "thread_id")
            #expect(keys.first.map { $0["on_delete"] as String } == "CASCADE")
            let unique = try Row.fetchAll(db, sql: "PRAGMA index_list(thread_summary)").filter { ($0["unique"] as Int) == 1 }
            let uniqueColumns = try unique.map { index in
                try String.fetchAll(db, sql: "SELECT name FROM pragma_index_info(?)", arguments: [index["name"] as String])
            }
            #expect(uniqueColumns.contains(["thread_id"]))
        }
    }

    /// RF1-5: after a downgrade, the older build refuses the file and leaves it as it was.
    @Test func refusesADatabaseFromANewerBuild() throws {
        let url = Self.temporaryFile()
        defer { Self.remove(url) }
        let database = try AppDatabase.open(at: url)
        try database.writer.write { db in try db.execute(sql: "INSERT INTO grdb_migrations (identifier) VALUES ('v99')") }
        try database.close()
        let before = try Data(contentsOf: url)
        #expect(throws: AppDatabase.OpenError.newerSchema(unknownMigrations: ["v99"])) { try AppDatabase.open(at: url) }
        #expect(try Data(contentsOf: url) == before)
    }

    static func temporaryFile() -> URL {
        FileManager.default.temporaryDirectory.appending(path: "fermata-store-\(UUID()).sqlite")
    }

    static func remove(_ url: URL) {
        for suffix in ["", "-wal", "-shm"] {
            try? FileManager.default.removeItem(at: URL(fileURLWithPath: url.path + suffix))
        }
    }

    private static func keyColumns(_ columns: [Row]) -> [String] {
        columns.filter { ($0["pk"] as Int) > 0 }.map { $0["name"] as String }
    }

    private static func type(of column: String, in columns: [Row]) -> String? {
        columns.first { ($0["name"] as String) == column }.map { ($0["type"] as String).uppercased() }
    }
}
