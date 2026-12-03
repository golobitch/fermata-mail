#if DEBUG
import AppKit
import Foundation
import Testing
import WebKit
@testable import Fermata

/// `-snapshot` PNGs land outside the app's container, which macOS protects from other apps
/// (backlog: "Debug snapshots can't be read from outside the app").
@MainActor
struct DebugSnapshotTests {
    @Test func snapshotIsWrittenOutsideTheContainer() throws {
        let name = "test-\(UUID())"
        let bytes = Data("stand-in for a PNG".utf8)

        let url = try DebugSnapshot.write(bytes, name: name, index: 0)
        defer { try? FileManager.default.removeItem(at: url) }

        #expect(url.path == "/private/tmp/fermata-snapshots/\(name)-0.png")
        #expect(try Data(contentsOf: url) == bytes)
    }

    /// WebKit draws a page in another process, which `cacheDisplay` takes in (dark mode, DM2 step 1)
    /// while it holds the page's painting. A few seconds after a window stops showing, or if it
    /// never shows, as when a snapshot launch opens behind another app's window, WebKit lets the
    /// painting go, and the take would have the body blank (DM7: every message body, in every set).
    /// The red here is a box the page paints, not the page's background, which stays.
    @Test func webViewContentIsInTheImage() async throws {
        let frame = NSRect(x: 0, y: 0, width: 400, height: 300)
        let window = NSWindow(contentRect: frame, styleMask: [.borderless], backing: .buffered, defer: false)
        let content = NSView(frame: frame)
        window.contentView = content
        let webView = WKWebView(frame: NSRect(x: 100, y: 50, width: 200, height: 150))
        content.addSubview(webView)
        webView.loadHTMLString("<body style=\"margin:0\"><div style=\"height:150px;background:#FF0000\"></div></body>", baseURL: nil)
        let deadline = ContinuousClock.now + .seconds(10)
        while webView.isLoading, ContinuousClock.now < deadline { try await Task.sleep(for: .milliseconds(50)) }
        let isRed = { (colour: NSColor) in colour.redComponent > 0.8 && colour.greenComponent < 0.3 && colour.blueComponent < 0.3 }
        let centre = { (image: NSBitmapImageRep) in image.colorAt(x: image.pixelsWide / 2, y: image.pixelsHigh / 2)?.usingColorSpace(.sRGB) }
        let letGo = ContinuousClock.now + .seconds(15)
        while ContinuousClock.now < letGo, let painted = Self.cached(content).flatMap(centre), isRed(painted) {
            try await Task.sleep(for: .milliseconds(250))
        }
        try #require(Self.cached(content).flatMap(centre).map(isRed) == false, "WebKit has let the painting go")

        let image = try #require(await DebugSnapshot.image(of: window))

        // The web view's centre is the page's red, give or take the display's colour space; a
        // point of the window outside it is not.
        let inside = try #require(centre(image))
        #expect(isRed(inside))
        let outside = try #require(image.colorAt(x: 10, y: 10)?.usingColorSpace(.sRGB))
        #expect(!isRed(outside))
        #expect(webView.subviews.allSatisfy { !($0 is NSImageView) }, "the web view is left as it was")
    }

    /// The view as `cacheDisplay` alone takes it.
    static func cached(_ view: NSView) -> NSBitmapImageRep? {
        guard let bitmap = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return nil }
        view.cacheDisplay(in: view.bounds, to: bitmap)
        return bitmap
    }

    /// A field with focus draws its prompt, caret and height differently, so it gives up focus
    /// before each take (dark mode, DM2 review: the notes field in `calendar-week`).
    @Test func takingClearsFocus() {
        let frame = NSRect(x: 0, y: 0, width: 300, height: 100)
        let window = NSWindow(contentRect: frame, styleMask: [.borderless], backing: .buffered, defer: false)
        let field = NSTextField(frame: NSRect(x: 20, y: 40, width: 200, height: 22))
        window.contentView?.addSubview(field)
        window.makeFirstResponder(field)
        #expect(window.firstResponder is NSText, "the field is being edited")

        DebugSnapshot.prepare(window)

        #expect(window.firstResponder === window)
    }

    /// Two takes in a row must match before a window is written; a window that keeps changing
    /// is taken again, and reported if it never holds still.
    @Test func aWindowIsTakenOnceItHoldsStill() async {
        let still = Self.window(with: NSView(frame: NSRect(x: 0, y: 0, width: 80, height: 60)))
        let changing = Self.window(with: ChangingView(frame: NSRect(x: 0, y: 0, width: 80, height: 60)))

        let stillTake = await Self.take(still)
        #expect(stillTake.settled)
        #expect(stillTake.attempts == 2)
        #expect(stillTake.pngs.first??.isEmpty == false)

        let changingTake = await Self.take(changing)
        #expect(!changingTake.settled)
        #expect(changingTake.attempts == 4)
    }

    static func window(with view: NSView) -> NSWindow {
        let window = NSWindow(contentRect: view.frame, styleMask: [.borderless], backing: .buffered, defer: false)
        window.contentView = view
        return window
    }

    static func take(_ window: NSWindow) async -> (pngs: [Data?], settled: Bool, attempts: Int) {
        await withCheckedContinuation { continuation in
            DebugSnapshot.takeSettled([window], attempts: 4, interval: 0.02) { pngs, settled, attempts in
                continuation.resume(returning: (pngs, settled, attempts))
            }
        }
    }
}

/// Draws a different grey every time it is drawn.
private final class ChangingView: NSView {
    private var draws = 0

    override func draw(_ dirtyRect: NSRect) {
        draws += 1
        NSColor(white: CGFloat(draws % 10) / 10, alpha: 1).setFill()
        bounds.fill()
    }
}
#endif
