import FermataCore
import Foundation
import Testing
@testable import FermataSync

/// Task 2.8: an attachment is fetched on first open, kept on disk, and named safely.
@Suite(.timeLimit(.minutes(1)))
struct AttachmentDownloadTests {
    let store: MailStore
    let account: Account
    let folder = FileManager.default.temporaryDirectory.appending(path: "fermata-attachments-\(UUID())", directoryHint: .isDirectory)

    init() throws {
        store = MailStore(try AppDatabase.inMemory())
        account = SyncEngineTests.account("Personal")
        try store.save(account)
    }

    /// One synced message with an attachment of this name, and a running engine.
    func setUp(filename: String) async throws -> (SyncEngine, FakeMailBackend, FermataCore.Attachment) {
        let backend = FakeMailBackend(accountID: account.id, mailboxes: ["INBOX"])
        await backend.script("INBOX", SyncEngineTests.batch([SyncEngineTests.mail("i-1", header: "<one>")], cursor: "c1"))
        await backend.serveAttachment(Data("PDFDATA".utf8))
        let engine = SyncEngine(store: store, backend: { _ in backend }, parseBody: SyncEngineTests.parse, clock: ManualClock())
        await engine.start()
        let store = store
        #expect(try await eventually("synced") { (try? store.snapshot().messages.count) == 1 })
        let message = try #require(try store.snapshot().messages.first)
        let attachment = FermataCore.Attachment(id: UUID(), messageID: message.id, filename: filename, mimeType: "application/pdf",
                                    byteCount: 7, localPath: nil, partRef: "2")
        try store.saveBody(MessageBody(id: UUID(), messageID: message.id, plainText: "", sanitizedHTML: nil), attachments: [attachment])
        return (engine, backend, attachment)
    }

    @Test func downloadHappensOnce() async throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let (engine, backend, attachment) = try await setUp(filename: "Poročilo.pdf")

        let first = try await engine.download(attachment.id, into: folder)
        let second = try await engine.download(attachment.id, into: folder)

        #expect(first == second)
        #expect(first.lastPathComponent == "Poročilo.pdf")
        #expect(try Data(contentsOf: first) == Data("PDFDATA".utf8))
        #expect(await backend.attachmentCalls == ["2"])
        await engine.stop()
    }

    @Test(arguments: [("../../evil.sh", "evil.sh"), ("", "Attachment"), (".hidden", "hidden"), ("a/b:c.txt", "c.txt")])
    func hostileFileNameStaysInItsFolder(_ name: String, _ expected: String) async throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let (engine, _, attachment) = try await setUp(filename: name)

        let url = try await engine.download(attachment.id, into: folder)

        #expect(url.lastPathComponent == expected)
        #expect(url.standardizedFileURL.path.hasPrefix(folder.standardizedFileURL.path))
        await engine.stop()
    }
}
