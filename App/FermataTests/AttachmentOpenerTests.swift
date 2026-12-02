import FermataCore
import FermataSync
import Foundation
import Testing
@testable import Fermata
@testable import FermataScreens

/// Task 2.8: an attachment opens with the default app, fetched first if it isn't on disk yet.
struct AttachmentOpenerTests {
    final class Opened { var urls: [URL] = [] }
    struct Gone: Error {}

    static let attachment = FermataCore.Attachment(id: UUID(), messageID: UUID(), filename: "a.pdf", mimeType: "application/pdf",
                                                   byteCount: 3, localPath: nil, partRef: "2")

    @Test func firstOpenDownloadsThenOpens() async {
        let opened = Opened()
        let file = URL(filePath: "/tmp/fermata-a.pdf")
        let opener = AttachmentOpener(download: { _ in file }, open: { opened.urls.append($0) })

        #expect(await opener.open(Self.attachment) == nil)
        #expect(opened.urls == [file])
    }

    @Test func offlineFirstOpenSaysSo() async {
        let opener = AttachmentOpener(download: { _ in throw BackendError.transient(underlying: URLError(.notConnectedToInternet)) },
                                      open: { _ in })
        #expect(await opener.open(Self.attachment) == "Connect to the internet to open “a.pdf” for the first time.")
    }

    @Test func goneAttachmentSaysSo() async {
        let opener = AttachmentOpener(download: { _ in throw BackendError.permanent(underlying: Gone()) }, open: { _ in })
        #expect(await opener.open(Self.attachment) == "“a.pdf” is no longer on the server.")
    }

    @Test func removingAnAccountDeletesItsFiles() async throws {
        let test = try TestController()
        let account = iCloudAccount()
        try await test.controller.add(account, password: "abcd-efgh-ijkl-mnop")
        let folder = test.controller.attachmentsFolder.appending(path: account.id.uuidString, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try Data("x".utf8).write(to: folder.appending(path: "a.pdf"))

        try await test.controller.remove(account.id)

        #expect(!FileManager.default.fileExists(atPath: folder.path))
    }
}
