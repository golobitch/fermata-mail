#if DEBUG
import AppKit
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

    /// An alert's content view caches its icon alone, so a panel is taken with its frame: the
    /// quit question's text and buttons are in the `send-quit` snapshot.
    @Test func panelIsTakenWhole() {
        let alert = NSAlert()
        #expect(DebugSnapshot.capturedView(of: alert.window) === alert.window.contentView?.superview)

        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 100, height: 100), styleMask: [.titled], backing: .buffered,
                              defer: true)
        #expect(DebugSnapshot.capturedView(of: window) === window.contentView)
    }
}
#endif
