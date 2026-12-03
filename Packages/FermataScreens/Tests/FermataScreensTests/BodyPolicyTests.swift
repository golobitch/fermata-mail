import Foundation
import Testing
@testable import FermataScreens

/// Task 2.7: the document a message body is shown in (plan call 9). The tests that load it in
/// WebKit stay in the app (RemoteContentTests, BlockedImageTests).
struct BodyPolicyTests {
    /// RF-DM-1: in light, every body's document is the one it was shown in before dark mode, byte
    /// for byte. The expected documents in Fixtures/LightDocuments were written by that code.
    @Test func lightDocumentIsUnchanged() throws {
        let names = try BodyFixtures.allNames()
        #expect(names.count == 19)
        for name in names {
            #expect(BodyPolicy.document(for: try BodyFixtures.stored(name)) == (try BodyFixtures.lightDocument(name)), "\(name)")
        }
    }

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
}
