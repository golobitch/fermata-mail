import AppKit
import FermataCore
import FermataSync
import SwiftUI
import Testing
import WebKit
@testable import Fermata
@testable import FermataScreens

/// Dark mode, DM5 (spec section 13, "Message bodies"): each body drawn in a window of either
/// appearance, its computed styles read from the app's own script world, as the height check does.
/// Page scripts stay off throughout.
@MainActor
struct BodyAppearanceTests {
    /// The fixture set's plain email from a person, which is darkened, and its newsletter, which
    /// keeps its own colours.
    static let plainEmail = fixtureID(4, 11)
    static let newsletter = fixtureID(4, 12)

    /// Its own dark version, from a `prefers-color-scheme` rule (invented mail).
    static let ownDark = """
        <html><head><style>.page { background-color: #F7F3EE; color: #2B2B2B; } \
        @media (prefers-color-scheme: dark) { .page { background-color: #121212 !important; color: #EDEDED !important; } }\
        </style></head><body><div class="page" style="padding:24px">The choir rehearses in the east hall.</div></body></html>
        """

    @Test func darkenedBodyComputesContentBackground() async throws {
        let shown = try Shown(MessageBodyView(html: try Self.html(Self.plainEmail)) { _ in }, in: .darkAqua)
        #expect(try await shown.value(Self.pageBackground, becomes: Self.css(PaletteColour.content.dark)))
        #expect(try await shown.value("getComputedStyle(document.body).color") == Self.css(PaletteColour.text.dark))
        // The signature's rgb(34,34,34) was the default dark grey, and the link has no colour of its own.
        #expect(try await shown.value("getComputedStyle(document.querySelector('.gmail_signature div')).color")
            == Self.css(PaletteColour.text.dark))
        #expect(try await shown.value("getComputedStyle(document.querySelector('a')).color") == Self.css(PaletteColour.accentText.dark))
        #expect(Appearance(shown.webView.effectiveAppearance) == .dark)
        #expect(shown.lineIsDrawn() == false)

        // With no doctype the page is in quirks mode, where a table would start again from black.
        let table = try Shown(MessageBodyView(html: "<table><tr><td>Cell</td></tr></table>") { _ in }, in: .darkAqua)
        #expect(try await table.value(Self.pageBackground, becomes: Self.css(PaletteColour.content.dark)))
        #expect(try await table.value("document.compatMode") == "BackCompat")
        #expect(try await table.value("getComputedStyle(document.querySelector('td')).color") == Self.css(PaletteColour.text.dark))
    }

    /// Plan call 7: the newsletter is drawn as its sender made it, in a light web view on a light
    /// page in the dark window, with the line under it.
    @Test func ownColoursBodyDrawsInAqua() async throws {
        let shown = try Shown(MessageBodyView(html: try Self.html(Self.newsletter)) { _ in }, in: .darkAqua)
        #expect(try await shown.value("getComputedStyle(document.querySelector('td')).backgroundColor", becomes: "rgb(31, 58, 95)"))
        #expect(shown.webView.effectiveAppearance.name == .aqua)
        #expect(try await shown.value("String(matchMedia('(prefers-color-scheme: dark)').matches)") == "false")
        #expect(try await shown.value(Self.pageBackground) == Self.transparent, "not darkened")
        #expect(shown.webView.frame.width <= 640)
        #expect(shown.lineIsDrawn())
    }

    /// DM6, "Show original": the darkened email drawn as its sender made it, in a light web view on
    /// the light page, as one the rule keeps in its own colours; DM5's line is not drawn, since the
    /// reading pane's bar says why.
    @Test func originalDrawsADarkenedBodyInAqua() async throws {
        let shown = try Shown(MessageBodyView(html: try Self.html(Self.plainEmail), original: true) { _ in }, in: .darkAqua)
        // The signature's own dark grey, which darkening would have made `text`.
        #expect(try await shown.value("getComputedStyle(document.querySelector('.gmail_signature div')).color", becomes: "rgb(34, 34, 34)"))
        #expect(shown.webView.effectiveAppearance.name == .aqua)
        #expect(try await shown.value(Self.pageBackground) == Self.transparent, "not darkened")
        #expect(shown.webView.frame.width <= 640)
        #expect(shown.lineIsDrawn() == false)

        // The newsletter keeps its line whatever is asked: the rule keeps it in its own colours.
        let newsletter = try Shown(MessageBodyView(html: try Self.html(Self.newsletter), original: true) { _ in }, in: .darkAqua)
        #expect(try await newsletter.value("getComputedStyle(document.querySelector('td')).backgroundColor", becomes: "rgb(31, 58, 95)"))
        #expect(newsletter.lineIsDrawn())
    }

    @Test func ownDarkBodyFollowsDark() async throws {
        let shown = try Shown(MessageBodyView(html: HTMLSanitizer.sanitize(Self.ownDark)) { _ in }, in: .darkAqua)
        #expect(try await shown.value("getComputedStyle(document.querySelector('.page')).backgroundColor", becomes: "rgb(18, 18, 18)"))
        #expect(try await shown.value("getComputedStyle(document.querySelector('.page')).color") == "rgb(237, 237, 237)")
        #expect(try await shown.value(Self.pageBackground) == Self.transparent, "not darkened")
        #expect(Appearance(shown.webView.effectiveAppearance) == .dark)
        #expect(shown.lineIsDrawn() == false)
    }

    /// DM5 fix round: an email whose only dark signal is a `prefers-color-scheme` rule colours its
    /// own text and boxes but leaves the page behind them alone. In a dark window that page, the
    /// 8 px margin round the body included, is dark, not white, and text it leaves alone is light.
    @Test func ownDarkBodyIsOnADarkPage() async throws {
        let shown = try Shown(MessageBodyView(html: HTMLSanitizer.sanitize(Self.ownDark)) { _ in }, in: .darkAqua)
        #expect(try await shown.value("getComputedStyle(document.querySelector('.page')).backgroundColor", becomes: "rgb(18, 18, 18)"))
        let margin = try #require(try await shown.drawnColour(at: CGPoint(x: 3, y: 3)))
        #expect(margin.brightnessComponent < 0.3, "the margin is drawn \(margin)")
        #expect(try await shown.value("getComputedStyle(document.body).color") != "rgb(0, 0, 0)")
    }

    /// RF-DM-6: a body on screen follows the switch, both ways, in the same web view.
    @Test func bodyOnScreenFollowsTheSwitch() async throws {
        let shown = try Shown(MessageBodyView(html: try Self.html(Self.plainEmail)) { _ in }, in: .darkAqua)
        let webView = shown.webView
        #expect(try await shown.value(Self.pageBackground, becomes: Self.css(PaletteColour.content.dark)))
        shown.window.appearance = NSAppearance(named: .aqua)
        #expect(try await shown.value(Self.pageBackground, becomes: Self.transparent), "light: today's document")
        shown.window.appearance = NSAppearance(named: .darkAqua)
        #expect(try await shown.value(Self.pageBackground, becomes: Self.css(PaletteColour.content.dark)))
        #expect(try shown.currentWebView() === webView)
    }

    /// Call 4: the reading pane keeps its scroll position while the body is prepared again.
    @Test func paneKeepsItsScrollPositionAcrossTheSwitch() async throws {
        let model = try fixtureModel()
        let paragraphs = (1...120).map { "<p style=\"color:#222222\">Paragraph \($0) of a long message, with enough words to wrap.</p>" }
        model.bodies.removeAll { $0.messageID == Self.plainEmail }
        model.bodies.append(MessageBody(id: UUID(), messageID: Self.plainEmail, plainText: nil, sanitizedHTML: paragraphs.joined()))
        let reading = try #require(ReadingPaneModel(messageID: Self.plainEmail, model: model, appearance: .dark))
        let shown = try Shown(ReadingPane(pane: reading).environment(model), in: .darkAqua, size: NSSize(width: 700, height: 700))
        #expect(try await shown.value(Self.pageBackground, becomes: Self.css(PaletteColour.content.dark)))
        try await shown.waitForHeight(above: 1400)
        let pane = try #require(Shown.descendants(of: shown.host).compactMap { $0 as? NSScrollView }.first)
        pane.contentView.scroll(to: NSPoint(x: 0, y: 600))
        pane.reflectScrolledClipView(pane.contentView)
        #expect(pane.contentView.bounds.origin.y == 600)

        shown.window.appearance = NSAppearance(named: .aqua)
        #expect(try await shown.value(Self.pageBackground, becomes: Self.transparent))
        try await Task.sleep(for: .milliseconds(300))
        shown.host.layoutSubtreeIfNeeded()
        #expect(pane.contentView.bounds.origin.y == 600)

        shown.window.appearance = NSAppearance(named: .darkAqua)
        #expect(try await shown.value(Self.pageBackground, becomes: Self.css(PaletteColour.content.dark)))
        try await Task.sleep(for: .milliseconds(300))
        shown.host.layoutSubtreeIfNeeded()
        #expect(pane.contentView.bounds.origin.y == 600)
    }

    /// DM5 fix round 4, ruling D: a web view the pane keeps for another message's body loads that
    /// body, even one that differs only where Swift's `==` takes two strings as one, as ";" and
    /// U+037E in a style. WebKit reads them apart: the second paragraph sets no background.
    @Test func aKeptWebViewLoadsABodyThatDiffersInItsBytes() async throws {
        let first = #"<p id="x" style="color:#000;background-color:#ffff00">Minutes attached.</p>"#
        let second = "<p id=\"x\" style=\"color:#000\u{37E}background-color:#ffff00\">Minutes attached.</p>"
        #expect(first == second, "one string to Swift")
        let holder = HeldBody.Holder(messageID: 1, html: first)
        let shown = try Shown(HeldBody(holder: holder), in: .aqua)
        let background = "getComputedStyle(document.getElementById('x')).backgroundColor"
        #expect(try await shown.value(background, becomes: "rgb(255, 255, 0)"))
        holder.messageID = 2
        holder.html = second
        #expect(try await shown.value(background, becomes: Self.transparent), "the second body is loaded")
        #expect(try shown.currentWebView() === shown.webView)
    }

    /// Final review, I2: a body is darkened as stored, and the images its own parts carry are
    /// inlined after, as `BodyPolicy.document(inline:)` does. So the page is drawn as the pane
    /// decided, and darkening never reads the images' bytes. A part whose type reads, once inlined,
    /// as markup darkening doesn't follow (here "<svg") had the page drawn in its own colours in the
    /// dark web view: black text on the dark pane.
    @Test func aBodyIsDarkenedBeforeItsImagesAreInlined() async throws {
        let html = HTMLSanitizer.sanitize(#"<p>Plan attached.</p><img src="cid:plan@example.test" width="20" height="20" alt="Plan">"#)
        let part = InlinePart(contentID: "plan@example.test", mimeType: "image/x-<svg", data: InlineImageTests.pixel)
        #expect(BodyDrawing(ofSanitisedHTML: html, in: .dark) == .darkened)
        let shown = try Shown(MessageBodyView(html: html, inline: [part]) { _ in }, in: .darkAqua)
        #expect(try await shown.value(Self.pageBackground, becomes: Self.css(PaletteColour.content.dark)))
        #expect(try await shown.value("getComputedStyle(document.querySelector('p')).color") == Self.css(PaletteColour.text.dark))
        #expect(try await shown.value("document.images[0].getAttribute('src').slice(0, 5)") == "data:", "the image is inlined")
    }

    /// I2: the parts a body's images come from arrive after it is first shown (`ReadingPane`); the
    /// body is loaded again with them, in the same web view.
    @Test func aBodyIsLoadedAgainWhenItsPartsArrive() async throws {
        let html = HTMLSanitizer.sanitize(#"<p>Plan attached.</p><img src="cid:plan@example.test" width="20" height="20" alt="Plan">"#)
        let holder = HeldBody.Holder(messageID: 1, html: html)
        let shown = try Shown(HeldBody(holder: holder), in: .darkAqua)
        let images = "String(document.images.length)"
        #expect(try await shown.value(Self.pageBackground, becomes: Self.css(PaletteColour.content.dark)))
        #expect(try await shown.value(images) == "0", "a blocked image's box stands in for it")
        holder.inline = [InlinePart(contentID: "plan@example.test", mimeType: "image/png", data: InlineImageTests.pixel)]
        #expect(try await shown.value(images, becomes: "1"))
        #expect(try await shown.value(Self.pageBackground) == Self.css(PaletteColour.content.dark))
        #expect(try shown.currentWebView() === shown.webView)
    }

    static let pageBackground = "getComputedStyle(document.documentElement).backgroundColor"
    static let transparent = "rgba(0, 0, 0, 0)"

    /// A colour as `getComputedStyle` writes it.
    static func css(_ colour: RGBA) -> String {
        let channels = [colour.red, colour.green, colour.blue].map { String(Int(($0 * 255).rounded())) }
        return "rgb(" + channels.joined(separator: ", ") + ")"
    }

    static func html(_ messageID: Message.ID) throws -> String {
        try #require(try fixtureModel().bodies.first { $0.messageID == messageID }?.sanitizedHTML)
    }

    /// A view in an offscreen window of the given appearance, with its message body's web view.
    struct Shown {
        let window: NSWindow
        let host: NSView
        let webView: WKWebView

        init(_ view: some View, in appearance: NSAppearance.Name, size: NSSize = NSSize(width: 760, height: 1000)) throws {
            let frame = NSRect(origin: .zero, size: size)
            window = NSWindow(contentRect: frame, styleMask: [.borderless], backing: .buffered, defer: false)
            window.appearance = NSAppearance(named: appearance)
            host = NSHostingView(rootView: view.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading))
            window.contentView = host
            host.frame = frame
            host.layoutSubtreeIfNeeded()
            webView = try #require(Self.descendants(of: host).compactMap { $0 as? WKWebView }.first)
        }

        func currentWebView() throws -> WKWebView {
            try #require(Self.descendants(of: host).compactMap { $0 as? WKWebView }.first)
        }

        /// `script`'s value, once it is `wanted` or ten seconds have passed: whether it became so.
        func value(_ script: String, becomes wanted: String) async throws -> Bool {
            let deadline = ContinuousClock.now + .seconds(10)
            while ContinuousClock.now < deadline {
                host.layoutSubtreeIfNeeded()
                if try await value(script) == wanted { return true }
                try await Task.sleep(for: .milliseconds(50))
            }
            Issue.record("\(script) is \(try await value(script)), not \(wanted)")
            return false
        }

        /// `script`'s value now, evaluated in the app's own world; page scripts are off.
        func value(_ script: String) async throws -> String {
            let result = try? await webView.evaluateJavaScript(script, in: nil, contentWorld: .defaultClient)
            return result.map { "\($0)" } ?? "(none)"
        }

        func waitForHeight(above height: CGFloat) async throws {
            let deadline = ContinuousClock.now + .seconds(10)
            while webView.frame.height <= height, ContinuousClock.now < deadline {
                try await Task.sleep(for: .milliseconds(50))
                host.layoutSubtreeIfNeeded()
            }
            try #require(webView.frame.height > height, "the body never grew")
        }

        /// Whether a line of text is drawn in the 30 pt under the web view: pixels of text, light
        /// on the dark window. Nothing else lies there.
        func lineIsDrawn() -> Bool {
            host.layoutSubtreeIfNeeded()
            guard let bitmap = host.bitmapImageRepForCachingDisplay(in: host.bounds) else { return false }
            host.cacheDisplay(in: host.bounds, to: bitmap)
            let scale = CGFloat(bitmap.pixelsWide) / host.bounds.width
            let below = webView.convert(webView.bounds, to: host)
            // The host is flipped, as is the bitmap's row order: y grows downwards in both.
            let top = host.isFlipped ? below.maxY : host.bounds.height - below.minY
            var lit = 0
            for y in stride(from: Int((top + 4) * scale), to: min(Int((top + 34) * scale), bitmap.pixelsHigh), by: 1) {
                for x in stride(from: Int(below.minX * scale), to: Int(below.maxX * scale), by: 2) {
                    guard let colour = bitmap.colorAt(x: x, y: y)?.usingColorSpace(.sRGB), colour.alphaComponent > 0.5 else { continue }
                    if colour.brightnessComponent > 0.45 { lit += 1 }
                }
            }
            return lit > 20
        }

        /// The colour the web view draws at `point`, in its own points, from a snapshot of what it
        /// renders: the page's canvas where the email paints nothing.
        func drawnColour(at point: CGPoint) async throws -> NSColor? {
            host.layoutSubtreeIfNeeded()
            let configuration = WKSnapshotConfiguration()
            configuration.rect = CGRect(x: 0, y: 0, width: 20, height: 20)
            let image = try await webView.takeSnapshot(configuration: configuration)
            guard let picture = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return nil }
            let bitmap = NSBitmapImageRep(cgImage: picture)
            let scale = CGFloat(bitmap.pixelsWide) / configuration.rect.width
            return bitmap.colorAt(x: Int(point.x * scale), y: Int(point.y * scale))?.usingColorSpace(.sRGB)
        }

        static func descendants(of view: NSView) -> [NSView] {
            view.subviews.flatMap { [$0] + descendants(of: $0) }
        }
    }
}

/// A message and its body, which a test changes while they are shown, as the reading pane
/// changes them when another message is picked: the same body view, given the new HTML.
private struct HeldBody: View {
    @Observable final class Holder {
        var messageID: Int
        var html: String
        var inline: [InlinePart] = []

        init(messageID: Int, html: String) {
            self.messageID = messageID
            self.html = html
        }
    }

    let holder: Holder

    var body: some View {
        VStack(alignment: .leading) {
            Text("Message \(holder.messageID)")
            MessageBodyView(html: holder.html, inline: holder.inline) { url in NSWorkspace.shared.open(url) }
        }
    }
}
