import Foundation
import GRDB
import Testing
@testable import FermataCore

/// Dark mode, DM6: the senders whose mail always opens in its original colours, kept as
/// Fermata-only state by address, as the remote-content allow list is (plan call 8).
struct OriginalColoursStoreTests {
    @Test func setAndReadByLowerCasedAddress() throws {
        let store = MailStore(try AppDatabase.inMemory())
        #expect(try !store.showsOriginalColours(for: "news@example.test"))

        try store.setOriginalColours(true, for: "News@Example.test")
        try store.setOriginalColours(true, for: "news@example.test")

        #expect(try store.showsOriginalColours(for: "NEWS@example.test"))
        #expect(try !store.showsOriginalColours(for: "other@example.test"))
        let addresses = try store.writer.read { db in try String.fetchAll(db, sql: "SELECT address FROM original_colours_sender") }
        #expect(addresses == ["news@example.test"], "one row per address, whatever its case")
        #expect(try store.snapshot().originalColoursSenders == ["news@example.test"])
    }

    /// Undo keeps the row, with `original` false and a later modified-at, so v2 can sync an undo by
    /// its time; a deleted row would leave nothing to compare.
    @Test func undoKeepsTheRowWithANewModifiedAt() async throws {
        let store = MailStore(try AppDatabase.inMemory())
        try store.setOriginalColours(true, for: "news@example.test")
        let before = try #require(try Self.row(in: store))
        // Times are kept to the millisecond.
        try await Task.sleep(for: .milliseconds(10))

        try store.setOriginalColours(false, for: "News@Example.test")

        let after = try #require(try Self.row(in: store))
        #expect(after.id == before.id, "the same row")
        #expect(!after.original)
        #expect(after.modifiedAt > before.modifiedAt)
        #expect(try !store.showsOriginalColours(for: "news@example.test"))
        #expect(try store.snapshot().originalColoursSenders.isEmpty, "the snapshot holds only senders whose mail opens in original")
    }

    /// Stands in for a relaunch: the choice is in the file, not in memory.
    @Test func survivesReopeningTheStore() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "fermata-original-\(UUID())", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let url = folder.appending(path: "fermata.sqlite")
        let store = MailStore(try AppDatabase.open(at: url))

        try store.setOriginalColours(true, for: "Rok.Mlakar@Example.test")
        try store.setOriginalColours(true, for: "news@example.test")
        try store.setOriginalColours(false, for: "news@example.test")

        let reopened = MailStore(try AppDatabase.open(at: url))
        #expect(try reopened.showsOriginalColours(for: "rok.mlakar@example.test"))
        #expect(try !reopened.showsOriginalColours(for: "news@example.test"))
        #expect(try reopened.snapshot().originalColoursSenders == ["rok.mlakar@example.test"])
    }

    @Test func originalColoursAreFermataOnlyState() {
        #expect(AppDatabase.fermataOnlyTables.contains("original_colours_sender"))
    }

    private struct Stored {
        let id: UUID
        let original: Bool
        let modifiedAt: Date
    }

    private static func row(in store: MailStore) throws -> Stored? {
        try store.writer.read { db in
            try Row.fetchOne(db, sql: "SELECT id, original, modified_at FROM original_colours_sender").map {
                Stored(id: $0["id"], original: $0["original"], modifiedAt: $0["modified_at"])
            }
        }
    }
}
