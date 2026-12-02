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
        // The worker downloads the body after the headers, replacing its attachment rows; the
        // test's own attachment goes in after that.
        #expect(try await eventually("body stored") { (try? store.snapshot().bodiedMessageIDs.contains(message.id)) == true })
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

    /// Final review I10: two attachments with one name keep their own files.
    @Test func sameNameAttachmentsKeepTheirOwnFiles() async throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let (engine, backend, first) = try await setUp(filename: "invoice.pdf")
        let second = FermataCore.Attachment(id: UUID(), messageID: first.messageID, filename: "invoice.pdf", mimeType: "application/pdf",
                                            byteCount: 7, localPath: nil, partRef: "3")
        try store.saveBody(MessageBody(id: UUID(), messageID: first.messageID, plainText: "", sanitizedHTML: nil), attachments: [first, second])
        await backend.serveAttachment(Data("SECOND".utf8), for: "3")

        let one = try await engine.download(first.id, into: folder)
        let two = try await engine.download(second.id, into: folder)

        #expect(one != two)
        #expect(try Data(contentsOf: one) == Data("PDFDATA".utf8))
        #expect(try Data(contentsOf: two) == Data("SECOND".utf8))
        #expect(one.lastPathComponent == "invoice.pdf" && two.lastPathComponent == "invoice.pdf")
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
