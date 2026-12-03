import FermataCore
import FermataSync
import Foundation
@testable import FermataScreens

/// A sync controller on a fresh database file and a Keychain service of its own; no account
/// syncs unless the test hands over a backend. `swift test` runs unsigned, so the Keychain is the
/// file-based one, as in FermataSync's tests; the app's tests cover the data-protection keychain.
struct TestController {
    let controller: SyncController
    let databaseURL: URL
    let keychain: Keychain

    init(backend: @escaping SyncController.Backends = { _ in nil }) throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "fermata-tests-\(UUID())", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        databaseURL = folder.appending(path: "fermata.sqlite")
        keychain = Keychain(service: "com.fermata-mail.tests.\(UUID())", store: .fileBased)
        controller = SyncController(database: try AppDatabase.open(at: databaseURL), keychain: keychain, backend: backend,
                                    attachments: folder.appending(path: "Attachments", directoryHint: .isDirectory))
    }

    /// The database file and its write-ahead log, as bytes.
    func databaseFiles() throws -> [Data] {
        try [databaseURL, URL(filePath: databaseURL.path + "-wal")]
            .filter { FileManager.default.fileExists(atPath: $0.path) }
            .map { try Data(contentsOf: $0) }
    }
}

nonisolated func iCloudAccount(_ address: String = "ana@icloud.test", colour: String = "#3B6FE0") -> Account {
    Account(id: UUID(), provider: .iCloud, serviceName: "iCloud", displayName: "iCloud", address: address,
            colorHex: colour, syncsMail: true, syncsCalendar: false)
}

nonisolated func googleAccount(_ address: String = "ana@example.test", status: Account.SyncStatus = .ok) -> Account {
    Account(id: UUID(), provider: .google, serviceName: "Google Workspace", displayName: "Example", address: address,
            colorHex: "#3B6FE0", syncsMail: true, syncsCalendar: false, syncStatus: status)
}

/// Waits, in real time, until `condition` holds.
func eventually(_ timeout: Duration = .seconds(5), _ condition: () async throws -> Bool) async rethrows -> Bool {
    let deadline = ContinuousClock.now + timeout
    while ContinuousClock.now < deadline {
        if try await condition() { return true }
        try? await Task.sleep(for: .milliseconds(10))
    }
    return false
}
