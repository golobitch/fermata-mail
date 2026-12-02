import AppKit
import FermataCore
import Foundation
import Testing
import WebKit
@testable import Fermata

/// Task 2.7: a listed sender's mail loads images, and only images (plan call 9).
struct RemoteContentTests {
    static let probeImage = "<img src=\"fermata-probe://host/a.png\">"

    @Test func listedSenderLoadsImagesOnly() async throws {
        let probe = ProbeSchemeHandler()
        let page = Self.probeImage + """
            <script src="fermata-probe://host/s.js"></script>
            <iframe src="fermata-probe://host/f.html"></iframe>
            <link rel="stylesheet" href="fermata-probe://host/c.css">
            <style>@font-face { font-family: X; src: url("fermata-probe://host/f.woff"); } p { font-family: X; }</style>
            <video src="fermata-probe://host/v.mp4"></video><p>Text</p>
            """

        let rendered = try await MessageBodyViewTests().render(page, probe: probe, remote: .allowed)

        #expect(probe.requests.map(\.lastPathComponent) == ["a.png"])
        withExtendedLifetime(rendered) {}
    }

    @Test func unlistedSenderLoadsNothing() async throws {
        let probe = ProbeSchemeHandler()
        let rendered = try await MessageBodyViewTests().render(Self.probeImage, probe: probe, remote: .blocked)
        #expect(probe.requests.isEmpty)
        withExtendedLifetime(rendered) {}
    }

    @Test func scriptsNeverRunForAListedSender() async throws {
        let page = "<html><head><title>original</title></head><body><script>document.title = 'ran'</script>Hi</body></html>"
        let rendered = try await MessageBodyViewTests().render(page, remote: .allowed)
        #expect(rendered.webView.title == "original")
    }

    @Test func dnsPrefetchIsOff() {
        let document = BodyPolicy.document(for: "<a href=\"https://tracker.example.test/\">x</a>", remote: .allowed)
        #expect(document.contains("<meta http-equiv=\"x-dns-prefetch-control\" content=\"off\">"))
        #expect(document.hasPrefix("<meta http-equiv=\"Content-Security-Policy\""))
    }

    @Test func remoteContentIsNoticed() {
        #expect(RemoteContentDecision.hasRemoteContent("<img src=\"https://example.test/a.png\">"))
        #expect(RemoteContentDecision.hasRemoteContent("<td style=\"background: url('http://example.test/b.png')\">"))
        #expect(!RemoteContentDecision.hasRemoteContent("<img src=\"data:image/png;base64,AAAA\"><a href=\"https://example.test\">x</a>"))
    }

    @Test func alwaysIsOfferedOnlyForAuthenticatedSenders() throws {
        let model = try fixtureModel()
        var message = try #require(model.messages.first)
        message.authentication = .pass
        #expect(RemoteContentDecision.offersAlways(for: message))
        message.authentication = .fail
        #expect(!RemoteContentDecision.offersAlways(for: message))
        message.authentication = nil
        #expect(!RemoteContentDecision.offersAlways(for: message))
    }

    @Test func listedSenderOrALoadOnceAllowsIt() throws {
        let model = try fixtureModel()
        var message = try #require(model.messages.first)
        message.authentication = .pass
        #expect(RemoteContentDecision.mode(for: message, model: model) == .blocked)
        model.loadedRemoteContent.insert(message.id)
        #expect(RemoteContentDecision.mode(for: message, model: model) == .allowed)
        model.loadedRemoteContent = []
        model.remoteContentSenders = [message.from.address.uppercased()]
        #expect(RemoteContentDecision.mode(for: message, model: model) == .allowed, "addresses match whatever their case")
    }

    /// Final review I1: a forged From can't use a listed sender's place (plan call 9).
    @Test func listedSenderNeedsAuthentication() throws {
        let model = try fixtureModel()
        var message = try #require(model.messages.first)
        model.remoteContentSenders = [message.from.address.lowercased()]
        for result: Message.AuthenticationResult? in [.fail, nil] {
            message.authentication = result
            #expect(RemoteContentDecision.mode(for: message, model: model) == .blocked, "\(String(describing: result))")
        }
    }
}
