import AppKit
import FermataCore
import FermataSync
import Foundation
import Testing
import WebKit
@testable import Fermata
@testable import FermataScreens

/// Task 2.7a: inline images come from the message's own parts, as data: URLs; nothing loads
/// from anywhere else.
struct InlineImageTests {
    /// A 1 × 1 PNG.
    static let pixel = Data(base64Encoded: "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8DwHwAFBQIAX8jx0gAAAABJRU5ErkJggg==")!
    static let logo = InlinePart(contentID: "logo@example.test", mimeType: "image/png", data: pixel)

    @Test func cidImagesBecomeDataURLs() {
        let document = BodyPolicy.document(for: "<img src=\"cid:logo@example.test\" width=\"80\" height=\"20\">", remote: .blocked, inline: [Self.logo])
        #expect(document.contains("src=\"data:image/png;base64,\(Self.pixel.base64EncodedString())\""))
        #expect(!document.contains("cid:"))
    }

    @Test func unknownCidIsTreatedAsBlocked() {
        let document = BodyPolicy.document(for: "<img src=\"cid:missing@example.test\" width=\"80\" height=\"20\" alt=\"Logo\">", remote: .blocked, inline: [Self.logo])
        #expect(!document.contains("cid:"))
        #expect(document.contains("<span class=\"fermata-placeholder\" style=\"width:80px;height:20px\">Logo</span>"))
    }

    @Test func svgPartsAreNeverInlined() {
        let vector = InlinePart(contentID: "v@example.test", mimeType: "image/svg+xml", data: Data("<svg/>".utf8))
        let document = BodyPolicy.document(for: "<img src=\"cid:v@example.test\">", remote: .blocked, inline: [vector])
        #expect(!document.contains("image/svg+xml"))
    }

    @Test func inlineImagesShowAndLoadNothingRemote() async throws {
        let probe = ProbeSchemeHandler()
        let html = BodyPolicy.inliningImages(in: "<p>Sig</p><img src=\"cid:logo@example.test\" width=\"1\" height=\"1\">", parts: [Self.logo])
        let rendered = try await MessageBodyViewTests().render(html, probe: probe, remote: .blocked)

        let width = try await rendered.webView.evaluateJavaScript("document.images.length ? document.images[0].naturalWidth : -1")
        #expect((width as? Int) == 1)
        #expect(probe.requests.isEmpty)
    }
}
