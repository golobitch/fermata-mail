import Foundation
import GRDB

/// The local store: one SQLite database (spec section 3), migrated forward on open.
public final class AppDatabase: Sendable {
    public enum OpenError: Error, Equatable {
        /// The file was written by a newer build (RF1-5); it is left untouched.
        case newerSchema(unknownMigrations: [String])
    }

    /// Tables holding Fermata-only state (spec section 5): UUID keys and a modified-at.
    /// Later phases append theirs.
    public static let fermataOnlyTables = ["snooze", "outbox", "draft", "remote_content_sender"]

    let writer: any DatabaseWriter

    private init(writer: any DatabaseWriter) {
        self.writer = writer
    }

    /// Opens (or creates) the database at `url` in WAL mode and migrates it forward.
    public static func open(at url: URL) throws -> AppDatabase {
        if FileManager.default.fileExists(atPath: url.path) {
            let unknown = try unknownMigrations(at: url)
            if !unknown.isEmpty { throw OpenError.newerSchema(unknownMigrations: unknown) }
        }
        let pool = try DatabasePool(path: url.path)
        try migrator.migrate(pool)
        return AppDatabase(writer: pool)
    }

    /// An empty database in memory, for tests.
    public static func inMemory() throws -> AppDatabase {
        let queue = try DatabaseQueue()
        try migrator.migrate(queue)
        return AppDatabase(writer: queue)
    }

    func close() throws {
        try writer.close()
    }

    /// Migrations the file has applied that this build does not know, read without writing.
    private static func unknownMigrations(at url: URL) throws -> [String] {
        var configuration = Configuration()
        configuration.readonly = true
        let probe = try DatabaseQueue(path: url.path, configuration: configuration)
        defer { try? probe.close() }
        let applied = try probe.read { db in
            try db.tableExists("grdb_migrations") ? String.fetchAll(db, sql: "SELECT identifier FROM grdb_migrations") : []
        }
        let known = Set(migrator.migrations)
        return applied.filter { !known.contains($0) }.sorted()
    }
}
