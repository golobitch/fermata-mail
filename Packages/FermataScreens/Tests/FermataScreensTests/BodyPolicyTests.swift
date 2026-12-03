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
}
