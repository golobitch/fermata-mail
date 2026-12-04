import FermataSync
import Foundation
import Testing
@testable import FermataScreens

/// Task 2.7: the document a message body is shown in (plan call 9). The tests that load it in
/// WebKit stay in the app (RemoteContentTests, BlockedImageTests).
struct BodyPolicyTests {
    /// RF-DM-1: in light, every body's document is the one it was shown in before dark mode, byte
    /// for byte, with remote content blocked and allowed. The expected documents in
    /// Fixtures/LightDocuments were written by that code. They are compared as UTF-8: Swift's
    /// `==` takes text in one Unicode normal form as equal to the same text in another.
    @Test func lightDocumentIsUnchanged() throws {
        let names = try BodyFixtures.allNames()
        #expect(names.count == 19)
        for name in names {
            let body = try BodyFixtures.stored(name)
            #expect(Array(BodyPolicy.document(for: body).utf8) == (try BodyFixtures.lightDocument(name)), "\(name)")
            #expect(Array(BodyPolicy.document(for: body, remote: .allowed).utf8) == (try BodyFixtures.lightDocument(name, remote: .allowed)),
                    "\(name), allowed")
        }
    }

    /// RF-DM-1 for a body that carries its own images, the parts it names by `cid:` shown as `data:`
    /// URLs (task 2.7a), and text in both Unicode normal forms, blocked and allowed.
    @Test func lightDocumentWithInlinePartsIsUnchanged() throws {
        let body = HTMLSanitizer.sanitize(Self.inlineBody)
        #expect(body.contains("cid:plan@example.test"))
        for remote in [RemoteContent.blocked, .allowed] {
            #expect(Array(BodyPolicy.document(for: body, remote: remote, inline: Self.inlineParts).utf8)
                == (try BodyFixtures.lightDocument("inline-parts", remote: remote)), "\(remote)")
        }
    }

    /// Invented mail: an image part, an SVG part and a text part, which are never inlined, a
    /// `cid:` no part answers, a remote image, and "café" composed and "Zoë" decomposed.
    static let inlineBody = """
        <p>Hi Sam, the plan for the caf\u{E9} on Friday, and Zoe\u{308}\u{2019}s notes:</p>
        <p><img src="cid:plan@example.test" width="120" height="40" alt="Plan"> \
        <img src="cid:badge@example.test" width="16" height="16" alt="Badge"> \
        <img src="cid:notes@example.test" width="20" height="20" alt="Notes"> \
        <img src="cid:missing@example.test" width="20" height="20" alt="Missing"> \
        <img src="https://images.example.test/banner.png" width="300" height="60" alt="Banner"></p>
        """

    static let inlineParts = [
        InlinePart(contentID: "plan@example.test", mimeType: "image/png", data: Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A])),
        InlinePart(contentID: "badge@example.test", mimeType: "image/svg+xml", data: Data("<svg/>".utf8)),
        InlinePart(contentID: "notes@example.test", mimeType: "text/plain", data: Data("Notes".utf8)),
    ]

    @Test func dnsPrefetchIsOff() {
        let document = BodyPolicy.document(for: "<a href=\"https://tracker.example.test/\">x</a>", remote: .allowed)
        #expect(document.contains("<meta http-equiv=\"x-dns-prefetch-control\" content=\"off\">"))
        #expect(document.hasPrefix("<meta http-equiv=\"Content-Security-Policy\""))
    }

    /// Dark mode, DM2: the box standing in for a blocked image takes its colours from the
    /// palette, and in light its stylesheet is still today's, character for character, but for
    /// the alt text, darkened from #8A8A8E so it reads at 4.5:1 (DM3, the owner's answer to Q2).
    @Test func imageBoxStyleInLight() {
        let document = BodyPolicy.document(for: "<img src=\"https://images.example.test/a.png\" width=\"120\" height=\"40\" alt=\"Logo\">")
        #expect(document.contains("""
            <style>.fermata-placeholder{display:inline-block;box-sizing:border-box;overflow:hidden;vertical-align:middle;\
            background:#F2F2F4;border:1px solid #E2E2E6;border-radius:3px;color:#6E6E72;font:12px -apple-system,sans-serif;\
            padding:2px 4px}</style>
            """))
    }

    /// DM5: in dark the box takes the image box's dark values, on a darkened page and in an email's
    /// own dark version. On the light page an email in its own colours sits on, it keeps the light.
    @Test func imageBoxStyleInDark() {
        let image = "<img src=\"https://images.example.test/a.png\" width=\"120\" height=\"40\" alt=\"Logo\">"
        let dark = "background:\(PaletteColour.imageBox.dark.cssHex);border:1px solid \(PaletteColour.imageBoxEdge.dark.cssHex);"
            + "border-radius:3px;color:\(PaletteColour.imageBoxText.dark.cssHex);"
        #expect(BodyPolicy.document(for: image, drawn: .darkened).contains(dark))
        #expect(BodyPolicy.document(for: image, drawn: .ownDark).contains(dark))
        #expect(BodyPolicy.document(for: image, drawn: .ownColours) == BodyPolicy.document(for: image))
    }

    /// Spec section 13 and plan call 7: in light every body is drawn as sent; in dark the look
    /// decides. Only a darkened body is rewritten: an email in its own colours gets the light
    /// document, and one with its own dark version is not rewritten.
    @Test func drawingFollowsTheLookAndTheAppearance() throws {
        for look in [BodyLook.darkened, .ownColours(.backgroundColour), .ownDark] {
            #expect(BodyDrawing(look, in: .light) == .light)
        }
        #expect(BodyDrawing(.darkened, in: .dark) == .darkened)
        #expect(BodyDrawing(.ownColours(.styleRule), in: .dark) == .ownColours)
        #expect(BodyDrawing(.ownDark, in: .dark) == .ownDark)
        #expect([BodyDrawing.light, .darkened, .ownColours, .ownDark].map(\.appearance) == [.light, .dark, .light, .dark])
        #expect(BodyDrawing.ownColoursLine == "This email sets its own colours, so Fermata shows it as the sender made it.")

        for name in try BodyFixtures.allNames() {
            let html = try BodyFixtures.stored(name)
            let light = BodyPolicy.document(for: html)
            #expect(BodyPolicy.document(for: html, drawn: .ownColours) == light, "\(name)")
            let end = "padding:2px 4px}</style>"
            let sent = try #require(light.components(separatedBy: end).last)
            #expect(BodyPolicy.document(for: html, drawn: .ownDark).hasSuffix(end + sent), "\(name): the body as sent")
        }
    }

    /// Final review, M1: the reading pane and the body view each ask how the body is drawn, on
    /// every render in dark, and the pane is made again for each snapshot the store sends. Asked
    /// again for the same body, the drawing is remembered, so it costs a small part of reading the
    /// body's look once (4.7 ms in release and 45 ms in Debug for 100 KB, before). Each time taken is
    /// the least of a few, so a test beside this one that asks for another body can't make every
    /// asking miss.
    @Test func theLastDrawingIsRemembered() throws {
        let paragraph = #"<p style="color:#222222">A paragraph of a long invented message, with enough words in it to wrap.</p>"#
        let html = String(repeating: paragraph, count: 1_500)
        let clock = ContinuousClock()
        let reading = try #require((0..<3).map { _ in clock.measure { _ = BodyLookRule.look(ofSanitisedHTML: html) } }.min())
        let again = try #require((0..<5).map { _ in
            _ = BodyDrawing(ofSanitisedHTML: html, in: .dark)
            return clock.measure { _ = BodyDrawing(ofSanitisedHTML: html, in: .dark) }
        }.min())
        #expect(again < reading / 10, "asked again: \(again); reading its look: \(reading)")
    }

    /// M1: the drawing remembered is the last body's by its bytes, as darkening's is. ";" and
    /// U+037E are one string to Swift's `==`, but not to the browser: the first body is darkened;
    /// the second, whose style WebKit reads as one declaration it can't be sure it keeps, is shown
    /// in its own colours.
    @Test func theLastDrawingIsRememberedByItsBytes() {
        let darkened = #"<span style="background:#ffff00;color:#000">Minutes attached.</span>"#
        let unreadable = "<span style=\"background:#ffff00\u{37E}color:#000\">Minutes attached.</span>"
        #expect(darkened == unreadable, "one string to Swift")
        for _ in 0..<20 {
            #expect(BodyDrawing(ofSanitisedHTML: darkened, in: .dark) == .darkened)
            #expect(BodyDrawing(ofSanitisedHTML: unreadable, in: .dark) == .ownColours)
        }
    }

    /// DM5 fix round: an email's own dark version is drawn on a dark page. Right after the
    /// security policy, the document says the page supports dark as well as light, unless the
    /// email says which schemes it supports itself, in a meta tag or in CSS, as `color-scheme` or
    /// the older `supported-color-schemes`, which WebKit still reads. Its own word then stands,
    /// even when it says light, and its document is as before. Nothing else changes.
    @Test func ownDarkPageSupportsDark() throws {
        let policy = "<meta http-equiv=\"Content-Security-Policy\" content=\"\(BodyPolicy.contentSecurityPolicy(.blocked))\">"
        let supportsDark = "<meta name=\"color-scheme\" content=\"light dark\">"
        let prefetch = "<meta http-equiv=\"x-dns-prefetch-control\" content=\"off\">"
        let media = "@media (prefers-color-scheme: dark) { p { color: #EDEDED; } }"
        let onlyTheMediaRule = [
            try BodyFixtures.stored("media-prefers-dark"),
            "<style>\(media)</style><p style=\"color: #2B2B2B\">The choir rehearses in the east hall.</p>",
        ]
        for html in onlyTheMediaRule {
            #expect(BodyLookRule.look(ofSanitisedHTML: html) == .ownDark, "\(html)")
            #expect(BodyPolicy.document(for: html, drawn: .ownDark).hasPrefix(policy + supportsDark + prefetch), "\(html)")
        }
        let ownWord = [
            try BodyFixtures.stored("meta-color-scheme"),
            try BodyFixtures.stored("supported-color-schemes"),
            "<meta name=\" Color-Scheme \" content=\"light\"><style>\(media)</style><p>The choir rehearses in the east hall.</p>",
            "<meta name=\"supported-color-schemes\" content=\"light\"><style>\(media)</style><p>The choir rehearses in the east hall.</p>",
            "<style>:root { color-scheme: light dark; }</style><p>The choir rehearses in the east hall.</p>",
            "<style>\(media) html { COLOR-SCHEME: only light; }</style><p>The choir rehearses in the east hall.</p>",
            "<style>\(media) :root { supported-color-schemes: light; }</style><p>The choir rehearses in the east hall.</p>",
            "<div style=\"color-scheme: dark\">The choir rehearses in the east hall.</div>",
        ]
        for html in ownWord {
            #expect(BodyLookRule.look(ofSanitisedHTML: html) == .ownDark, "\(html)")
            #expect(BodyPolicy.document(for: html, drawn: .ownDark).hasPrefix(policy + prefetch), "\(html)")
        }
        for name in try BodyFixtures.allNames() {
            let html = try BodyFixtures.stored(name)
            for drawing in [BodyDrawing.light, .darkened, .ownColours] {
                #expect(BodyPolicy.document(for: html, drawn: drawing).hasPrefix(policy + prefetch), "\(name), \(drawing)")
            }
        }
    }
}
