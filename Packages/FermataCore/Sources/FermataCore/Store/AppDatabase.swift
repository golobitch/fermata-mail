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
    public static let fermataOnlyTables = ["snooze", "outbox", "draft", "remote_content_sender", "original_colours_sender"]

    let writer: any DatabaseWriter
    /// Set for a read-only copy (`openReadOnly(at:)`): the folder holding it, removed with it.
    private let copyFolder: URL?

    private init(writer: any DatabaseWriter, copyFolder: URL? = nil) {
        self.writer = writer
        self.copyFolder = copyFolder
    }

    /// The copy's files go; a connection still open on them keeps reading until it closes.
    deinit {
        if let copyFolder { try? FileManager.default.removeItem(at: copyFolder) }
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

    /// The database at `url`, to read only (dark mode, DM1: the body report on the owner's store,
    /// which a Debug build shares with the release app). Nothing is migrated, and the file is never
    /// opened for writing, so builds of other branches still accept it.
    ///
    /// SQLite can't open a WAL database read-only unless its `-wal` and `-shm` exist or it may
    /// create them, which would write beside the store. So the file and its write-ahead log are
    /// copied into a folder of their own (on APFS a clone, so no time or space), and the copy is
    /// opened read-only. The copy holds the whole mailbox, so it goes when the database does, and
    /// at once if the open fails.
    public static func openReadOnly(at url: URL) throws -> AppDatabase {
        try openReadOnly(at: url, copyingInto: FileManager.default.temporaryDirectory)
    }

    /// The same, with the copy's folder made in `parent`, so a test can see what is left there.
    static func openReadOnly(at url: URL, copyingInto parent: URL) throws -> AppDatabase {
        let files = FileManager.default
        let folder = parent.appending(path: "fermata-read-only-\(UUID())", directoryHint: .isDirectory)
        try files.createDirectory(at: folder, withIntermediateDirectories: true)
        do {
            let copy = folder.appending(path: url.lastPathComponent)
            try files.copyItem(at: url, to: copy)
            let log = URL(filePath: url.path + "-wal")
            let copiedLog = URL(filePath: copy.path + "-wal")
            if files.fileExists(atPath: log.path) {
                try files.copyItem(at: log, to: copiedLog)
            } else {
                // A store closed cleanly has no log. An empty one is the same, and lets SQLite
                // open the copy read-only; it builds the `-shm` index in this folder.
                try Data().write(to: copiedLog)
            }
            var configuration = Configuration()
            configuration.readonly = true
            return AppDatabase(writer: try DatabaseQueue(path: copy.path, configuration: configuration), copyFolder: folder)
        } catch {
            try? files.removeItem(at: folder)
            throw error
        }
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
