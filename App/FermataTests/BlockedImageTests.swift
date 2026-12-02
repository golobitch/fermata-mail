import AppKit
import Foundation
import Testing
import WebKit
@testable import Fermata
@testable import FermataScreens

/// Task 2.7b: a blocked remote image never shows as a broken-image icon. Found in the phase 1
/// live check: a signature image showed broken.
struct BlockedImageTests {
    static let sized = "<img src=\"https://example.test/logo.png\" width=\"120\" height=\"40\" alt=\"Acme &amp; Co\">"
    static let unsized = "<img src=\"https://example.test/banner.png\">"
    static let pixel = "<img src=\"https://tracker.example.test/p.gif\" width=\"1\" height=\"1\">"
    static let inline = "<img src=\"data:image/png;base64,iVBORw0KGgo=\" width=\"10\" height=\"10\">"

    @Test func blockedImagesHaveNoSource() {
        let document = BodyPolicy.document(for: Self.sized + Self.unsized + Self.pixel, remote: .blocked)
        #expect(!document.contains("https://example.test"))
        #expect(!document.contains("tracker.example.test"))
    }

    @Test func sizedImageBecomesAPlaceholder() {
        let document = BodyPolicy.document(for: Self.sized, remote: .blocked)
        #expect(document.contains("<span class=\"fermata-placeholder\" style=\"width:120px;height:40px\">Acme &amp; Co</span>"))
    }

    @Test func unsizedImageAndTrackingPixelCollapse() {
        let document = BodyPolicy.document(for: "a" + Self.unsized + "b" + Self.pixel + "c", remote: .blocked)
        #expect(!document.contains("<img"))
        #expect(!document.contains("fermata-placeholder\""))
        #expect(document.hasSuffix("abc"))
    }

    @Test func inlineDataImagesStay() {
        #expect(BodyPolicy.document(for: Self.inline, remote: .blocked).contains(Self.inline))
    }

    @Test func loadingRemoteContentRestoresSources() {
        #expect(BodyPolicy.document(for: Self.sized, remote: .allowed).contains(Self.sized))
    }

    @Test func noBrokenImageIsDrawn() async throws {
        let rendered = try await MessageBodyViewTests().render("<p>Hi</p>" + Self.sized + Self.unsized + Self.pixel, remote: .blocked)
        let broken = try await rendered.webView.evaluateJavaScript(
            "Array.from(document.images).filter(i => i.complete && i.naturalWidth === 0 && getComputedStyle(i).display !== 'none').length")
        #expect((broken as? Int) == 0)
    }
}
