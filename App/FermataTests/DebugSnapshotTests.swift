#if DEBUG
import Foundation
import Testing
@testable import Fermata

/// `-snapshot` PNGs land outside the app's container, which macOS protects from other apps
/// (backlog: "Debug snapshots can't be read from outside the app").
struct DebugSnapshotTests {
    @Test func snapshotIsWrittenOutsideTheContainer() throws {
        let name = "test-\(UUID())"
        let bytes = Data("stand-in for a PNG".utf8)

        let url = try DebugSnapshot.write(bytes, name: name, index: 0)
        defer { try? FileManager.default.removeItem(at: url) }

        #expect(url.path == "/private/tmp/fermata-snapshots/\(name)-0.png")
        #expect(try Data(contentsOf: url) == bytes)
    }
}
#endif
