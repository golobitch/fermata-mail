import Foundation
import Testing
@testable import FermataCore

/// Task 2.7: the senders whose remote images load, kept as Fermata-only state.
struct RemoteContentStoreTests {
    @Test func allowListSurvivesARelaunch() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "fermata-remote-\(UUID())", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let url = folder.appending(path: "fermata.sqlite")
        let store = MailStore(try AppDatabase.open(at: url))

        try store.allowRemoteContent(from: "News@Example.test")
        try store.allowRemoteContent(from: "news@example.test")

        let reopened = MailStore(try AppDatabase.open(at: url))
        #expect(try reopened.allowsRemoteContent(from: "NEWS@example.test"))
        #expect(try !reopened.allowsRemoteContent(from: "other@example.test"))
        #expect(try reopened.snapshot().remoteContentSenders == ["news@example.test"])
    }

    @Test func allowListIsFermataOnlyState() {
        #expect(AppDatabase.fermataOnlyTables.contains("remote_content_sender"))
    }
}
