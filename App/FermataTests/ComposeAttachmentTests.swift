import FermataCore
import Foundation
import Testing
@testable import Fermata
@testable import FermataScreens

/// Task 2.5c: files attached to a draft are copied into the app's Drafts folder and leave with it.
struct ComposeAttachmentTests {
    struct Setup {
        let draftTests: ComposeDraftTests.Setup
        let folder: URL
        var compose: ComposeModel { draftTests.compose }
        var store: MailStore { draftTests.store }
    }

    static func setUp() throws -> Setup {
        let folder = FileManager.default.temporaryDirectory.appending(path: "fermata-drafts-\(UUID())", directoryHint: .isDirectory)
        let setup = try ComposeDraftTests.setUp(draftFiles: folder)
        return Setup(draftTests: setup, folder: folder)
    }

    static func file(_ name: String, _ bytes: String = "%PDF-") throws -> URL {
        let folder = FileManager.default.temporaryDirectory.appending(path: "fermata-source-\(UUID())", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = folder.appending(path: name)
        try Data(bytes.utf8).write(to: url)
        return url
    }

    @Test func attachingCopiesTheFileIntoTheDraftsFolder() throws {
        let setup = try Self.setUp()
        defer { try? FileManager.default.removeItem(at: setup.folder) }

        try setup.compose.attach(try Self.file("Poročilo.pdf"))
        setup.compose.close()

        let attachment = try #require(setup.compose.attachments.first)
        #expect(attachment.filename == "Poročilo.pdf")
        #expect(attachment.mimeType == "application/pdf")
        #expect(attachment.byteCount == 5)
        #expect(attachment.localPath.hasPrefix(setup.folder.path))
        #expect(try Data(contentsOf: URL(filePath: attachment.localPath)) == Data("%PDF-".utf8))
        #expect(try setup.store.draft(setup.draftTests.draftID)?.attachments == [attachment])
    }

    @Test func removingAnAttachmentDeletesItsCopy() throws {
        let setup = try Self.setUp()
        defer { try? FileManager.default.removeItem(at: setup.folder) }
        try setup.compose.attach(try Self.file("a.txt", "hello"))
        let attachment = try #require(setup.compose.attachments.first)

        setup.compose.removeAttachment(attachment.id)

        #expect(setup.compose.attachments.isEmpty)
        #expect(!FileManager.default.fileExists(atPath: attachment.localPath))
    }

    @Test func discardDeletesTheDraftsFiles() throws {
        let setup = try Self.setUp()
        defer { try? FileManager.default.removeItem(at: setup.folder) }
        try setup.compose.attach(try Self.file("a.txt", "hello"))
        let attachment = try #require(setup.compose.attachments.first)

        setup.compose.discard()

        #expect(!FileManager.default.fileExists(atPath: attachment.localPath))
    }

    @Test func oversizeMessageWarns() {
        #expect(ComposeModel.sizeWarning(total: 1_000, limit: 28_319_744, service: "iCloud") == nil)
        #expect(ComposeModel.sizeWarning(total: 28_319_745, limit: 28_319_744, service: "iCloud")
            == "This message is larger than iCloud accepts (27 MB).")
    }
}
