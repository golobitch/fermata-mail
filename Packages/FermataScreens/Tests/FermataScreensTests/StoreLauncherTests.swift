import FermataCore
import FermataSync
import Foundation
import Testing
@testable import FermataScreens

/// Task 2.0b: a mail database that won't open gets an alert, not a crash loop.
struct StoreLauncherTests {
    static let damaged = StoreLauncher.Alert(
        message: "Fermata couldn't open your mail database.",
        information: "The file may be damaged, or the disk may be full. Your mail is still on the server. Fermata will quit now.")

    /// A file that isn't a database, in a folder of its own; removed when the test ends.
    struct CorruptFile {
        let folder = FileManager.default.temporaryDirectory.appending(path: "fermata-tests-\(UUID())", directoryHint: .isDirectory)
        let bytes = Data((0..<4096).map { UInt8(truncatingIfNeeded: $0 &* 31 &+ 7) })
        var url: URL { folder.appending(path: "fermata.sqlite") }

        init() throws {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try bytes.write(to: url)
        }

        func remove() { try? FileManager.default.removeItem(at: folder) }
    }

    static func keychain() -> Keychain {
        Keychain(service: "com.fermata-mail.tests.\(UUID())", store: .fileBased)
    }

    @Test func corruptFileThrowsInsteadOfCrashing() throws {
        let file = try CorruptFile()
        defer { file.remove() }

        #expect(throws: (any Error).self) { _ = try StoreLauncher.open(at: file.url, keychain: Self.keychain(), googleClientID: nil) }
        #expect(try Data(contentsOf: file.url) == file.bytes, "the file is left as it was")
    }

    @Test func alertNamesTheProblemNotTheError() throws {
        let file = try CorruptFile()
        defer { file.remove() }
        do {
            _ = try StoreLauncher.open(at: file.url, keychain: Self.keychain(), googleClientID: nil)
            Issue.record("expected the open to fail")
        } catch {
            let alert = StoreLauncher.alert(for: error)
            #expect(alert == Self.damaged)
            let description = String(describing: error)
            #expect(!alert.message.contains(description) && !alert.information.contains(description))
        }
    }

    /// Plan call 11: a build without a client ID offers no Google sign-in.
    @Test func noClientIDMeansNoGoogleClient() {
        for missing in [nil, "", " "] as [String?] {
            #expect(StoreLauncher.googleClient(clientID: missing) == nil)
        }
        let client = StoreLauncher.googleClient(clientID: "test-client.apps.googleusercontent.com")
        #expect(client?.callbackScheme == "com.googleusercontent.apps.test-client")
    }

    @Test func newerSchemaKeepsItsAlert() {
        let alert = StoreLauncher.alert(for: AppDatabase.OpenError.newerSchema(unknownMigrations: ["v9"]))
        #expect(alert == StoreLauncher.Alert(message: "This copy of Fermata is older than your mail database.",
                                             information: "Install the newer version to open it."))
    }
}
