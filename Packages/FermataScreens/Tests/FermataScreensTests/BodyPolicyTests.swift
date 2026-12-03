import Testing
@testable import FermataScreens

/// Task 2.7: the document a message body is shown in (plan call 9). The tests that load it in
/// WebKit stay in the app (RemoteContentTests, BlockedImageTests).
struct BodyPolicyTests {
    @Test func dnsPrefetchIsOff() {
        let document = BodyPolicy.document(for: "<a href=\"https://tracker.example.test/\">x</a>", remote: .allowed)
        #expect(document.contains("<meta http-equiv=\"x-dns-prefetch-control\" content=\"off\">"))
        #expect(document.hasPrefix("<meta http-equiv=\"Content-Security-Policy\""))
    }

    /// Dark mode, DM2: the box standing in for a blocked image takes its colours from the
    /// palette, and in light its stylesheet is still today's, character for character.
    @Test func imageBoxStyleIsUnchangedInLight() {
        let document = BodyPolicy.document(for: "<img src=\"https://images.example.test/a.png\" width=\"120\" height=\"40\" alt=\"Logo\">")
        #expect(document.contains("""
            <style>.fermata-placeholder{display:inline-block;box-sizing:border-box;overflow:hidden;vertical-align:middle;\
            background:#F2F2F4;border:1px solid #E2E2E6;border-radius:3px;color:#8A8A8E;font:12px -apple-system,sans-serif;\
            padding:2px 4px}</style>
            """))
    }
}
