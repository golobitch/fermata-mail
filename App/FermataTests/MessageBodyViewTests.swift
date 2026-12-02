import AppKit
import Testing
import WebKit
@testable import Fermata
@testable import FermataScreens

/// Counts every request for `fermata-probe:` URLs. The body policy allows only `data:`, so a
/// probe URL stands for any remote host.
final class ProbeSchemeHandler: NSObject, WKURLSchemeHandler {
    private(set) var requests: [URL] = []

    func webView(_ webView: WKWebView, start task: any WKURLSchemeTask) {
        requests.append(task.request.url ?? URL(fileURLWithPath: "/"))
        task.didFailWithError(URLError(.cancelled))
    }

    func webView(_ webView: WKWebView, stop task: any WKURLSchemeTask) {}
}

/// Task 1.8: message HTML renders with page scripts off and nothing loaded from anywhere.
struct MessageBodyViewTests {
    /// A rendered body, kept alive with its delegate and window while the test reads it.
    struct Rendered {
        let webView: WKWebView
        let delegate: BodyNavigationDelegate
        let window: NSWindow
    }

    func render(_ html: String, probe: ProbeSchemeHandler = ProbeSchemeHandler(), remote: RemoteContent = .blocked) async throws -> Rendered {
        let webView = BodyWebKit.makeWebView(schemeHandlers: ["fermata-probe": probe])
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 600, height: 400), styleMask: [.borderless], backing: .buffered, defer: false)
        window.contentView = webView
        let delegate = BodyNavigationDelegate(openLink: { _ in })
        var finished = false
        delegate.onFinish = { finished = true }
        try await BodyWebKit.load(html, remote: remote, imageSchemes: ["fermata-probe"], in: webView, delegate: delegate)
        let deadline = ContinuousClock.now + .seconds(15)
        while !finished, ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(20))
        }
        #expect(finished, "the body never finished loading")
        // Time for any load the page might start after it finishes.
        try await Task.sleep(for: .seconds(1))
        return Rendered(webView: webView, delegate: delegate, window: window)
    }

    @Test func pageScriptsDoNotRun() async throws {
        let page = "<html><head><title>original</title></head><body><script>document.title = 'ran'</script>Hello</body></html>"
        let rendered = try await render(page)
        #expect(rendered.webView.title == "original")
    }

    /// RF1-2: no route out of a message reaches any host. Each route gets its own page: in one
    /// combined page an instant refresh hid every other load.
    @Test(arguments: [
        "<img src=\"fermata-probe://host/pixel.png\">",
        "<style>body { background: url(\"fermata-probe://host/background.png\"); }</style>Text",
        "<style>@import url(\"fermata-probe://host/import.css\");</style>Text",
        "<link rel=\"stylesheet\" href=\"fermata-probe://host/link.css\">Text",
        "<iframe src=\"fermata-probe://host/frame.html\"></iframe>",
        "<video poster=\"fermata-probe://host/poster.png\"></video>",
        "<meta http-equiv=\"refresh\" content=\"0; url=fermata-probe://host/refresh\">Text",
        "<form action=\"fermata-probe://host/form\" method=\"post\"><input name=\"q\" value=\"x\"></form><script>document.forms[0].submit()</script>",
    ])
    func noRemoteLoadByAnyRoute(_ route: String) async throws {
        let probe = ProbeSchemeHandler()
        _ = try await render("<html><head></head><body>\(route)</body></html>", probe: probe)
        #expect(probe.requests.isEmpty, "loaded: \(probe.requests)")
    }

    @Test func dataImagesStillShow() async throws {
        let pixel = "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNkYPhfDwAChwGA60e6kgAAAABJRU5ErkJggg=="
        let rendered = try await render("<html><body><img src=\"data:image/png;base64,\(pixel)\"></body></html>")
        let width = try await rendered.webView.evaluateJavaScript("document.images[0].naturalWidth", in: nil, contentWorld: .defaultClient)
        #expect(width as? Int == 1)
    }

    @Test func linkActivationOpensExternally() throws {
        let https = try #require(URL(string: "https://example.test/page"))
        let mail = try #require(URL(string: "mailto:ana@example.test"))
        let script = try #require(URL(string: "javascript:alert(1)"))
        let blank = try #require(URL(string: "about:blank"))
        #expect(BodyPolicy.decide(url: https, isLinkActivation: true, isInitialLoad: false) == .openExternally(https))
        #expect(BodyPolicy.decide(url: mail, isLinkActivation: true, isInitialLoad: false) == .openExternally(mail))
        #expect(BodyPolicy.decide(url: https, isLinkActivation: false, isInitialLoad: false) == .cancel)
        #expect(BodyPolicy.decide(url: script, isLinkActivation: true, isInitialLoad: false) == .cancel)
        #expect(BodyPolicy.decide(url: blank, isLinkActivation: false, isInitialLoad: true) == .allow)
        #expect(BodyPolicy.decide(url: blank, isLinkActivation: false, isInitialLoad: false) == .cancel)
    }

    /// Task 2.7 (backlog): the policy is the document's very first element, whatever comes
    /// before the message's own head, so WebKit always applies it.
    @Test func securityPolicyComesFirstInHead() {
        let meta = "<meta http-equiv=\"Content-Security-Policy\" content=\"\(BodyPolicy.contentSecurityPolicy)\">"
        for html in ["<html><HEAD><link rel=stylesheet href=x></HEAD><body>Hi</body></html>", "Just text",
                     "Text before<head><title>t</title></head>"] {
            #expect(BodyPolicy.document(for: html).hasPrefix(meta), "\(html)")
        }
    }
}
