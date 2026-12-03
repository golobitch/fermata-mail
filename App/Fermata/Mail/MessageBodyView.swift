import AppKit
import FermataScreens
import FermataSync
import SwiftUI
import WebKit

/// A message's sanitised HTML (task 1.8), as tall as its content so it scrolls with the
/// reading pane. Links open in the default browser.
///
/// Dark mode (DM5, spec section 13): it reads the colour scheme and draws the body as its look
/// says, darkened, in its own colours on a light page, or in its own dark version. When the scheme
/// changes it prepares the body again and reloads it in the same web view, so the pane around it
/// keeps its scroll position.
///
/// "Show original" (DM6): `original` draws a body the rule darkens in its own colours on the light
/// page, reloaded in the same web view, with no line under it; the reading pane's bar says why.
struct MessageBodyView: View {
    /// The body by its bytes, so a body the pane gives it in place of another is drawn, however
    /// alike Swift finds the two (`ExactHTML`).
    private let document: ExactHTML
    let remote: RemoteContent
    let inline: [InlinePart]
    let original: Bool
    let openLink: (URL) -> Void
    @Environment(\.colorScheme) private var colorScheme
    @State private var height: CGFloat = 120

    init(html: String, remote: RemoteContent = .blocked, inline: [InlinePart] = [], original: Bool = false,
         openLink: @escaping (URL) -> Void) {
        document = ExactHTML(html: html)
        self.remote = remote
        self.inline = inline
        self.original = original
        self.openLink = openLink
    }

    var body: some View {
        let html = document.html
        let ruled = BodyDrawing(ofSanitisedHTML: html, in: Appearance(colorScheme))
        let drawing = ruled.showingOriginal(original)
        OwnColoursPage(isOn: drawing == .ownColours, saysWhy: ruled == .ownColours) {
            BodyWebView(document: document, inline: inline, drawing: drawing, remote: remote, openLink: openLink, height: $height)
                .frame(height: height)
        }
    }
}

/// A body's HTML, the same as another only byte for byte (DM5 fix round 4, ruling D). Swift's `==`
/// takes two bodies the browser reads apart, ";" and U+037E in a style among them, as one; so
/// would SwiftUI, comparing a view's strings, and the web view would keep the body before.
private struct ExactHTML: Equatable {
    let html: String

    static func == (first: ExactHTML, second: ExactHTML) -> Bool {
        first.html.utf8.elementsEqual(second.html.utf8)
    }
}

/// Builds and loads web views for message bodies, with every lock from `BodyPolicy` on.
enum BodyWebKit {
    private static var ruleLists: [String: WKContentRuleList] = [:]

    /// A web view with page scripts off and no stored website data. Tests add scheme handlers.
    static func makeWebView(schemeHandlers: [String: any WKURLSchemeHandler] = [:]) -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        configuration.defaultWebpagePreferences.allowsContentJavaScript = false
        for (scheme, handler) in schemeHandlers {
            configuration.setURLSchemeHandler(handler, forURLScheme: scheme)
        }
        return BodyScrollingWebView(frame: .zero, configuration: configuration)
    }

    /// Adds the rule list for `remote`, then loads the body, prepared as `drawing` says, with the
    /// security policy first and the images its `inline` parts carry inlined last, so darkening
    /// reads the body as stored. Tests pass their own scheme for "remote" images.
    static func load(_ html: String, drawn drawing: BodyDrawing = .light, remote: RemoteContent = .blocked,
                     imageSchemes: [String] = ["https"], inline: [InlinePart] = [], in webView: WKWebView,
                     delegate: BodyNavigationDelegate) async throws {
        let rules = try await compiledRuleList(remote, imageSchemes: imageSchemes)
        let content = webView.configuration.userContentController
        content.removeAllContentRuleLists()
        content.add(rules)
        webView.navigationDelegate = delegate
        delegate.expectInitialLoad()
        let document = BodyPolicy.document(for: html, drawn: drawing, remote: remote, imageSchemes: imageSchemes, inline: inline)
        webView.loadHTMLString(document, baseURL: nil)
    }

    /// The appearance the web view draws `drawing` in: light for an email in its own colours,
    /// whatever the window's; otherwise the window's (nil).
    static func appearance(for drawing: BodyDrawing) -> NSAppearance? {
        drawing == .ownColours ? NSAppearance(named: .aqua) : nil
    }

    private static func compiledRuleList(_ remote: RemoteContent, imageSchemes: [String]) async throws -> WKContentRuleList {
        let identifier = remote == .blocked ? "fermata-message-body" : "fermata-message-body-images-" + imageSchemes.joined(separator: "-")
        if let cached = ruleLists[identifier] { return cached }
        guard let compiled = try await WKContentRuleListStore.default().compileContentRuleList(
            forIdentifier: identifier, encodedContentRuleList: BodyPolicy.ruleListJSON(remote, imageSchemes: imageSchemes))
        else { throw URLError(.cannotParseResponse) }
        ruleLists[identifier] = compiled
        return compiled
    }
}

/// Where a scroll over a message body goes. The body is as tall as its page, so up and down
/// belongs to the reading pane around it; sideways stays with a page wider than the pane. A
/// trackpad gesture keeps the direction it started in, momentum included.
struct BodyScrollRouting {
    private var toPane = true

    mutating func scrollsPane(_ event: NSEvent) -> Bool {
        let isMouseWheel = event.phase.isEmpty && event.momentumPhase.isEmpty
        if isMouseWheel || event.phase.contains(.began) {
            toPane = abs(event.scrollingDeltaY) >= abs(event.scrollingDeltaX)
        }
        return toPane
    }
}

/// A message body's web view. It passes the scrolls `BodyScrollRouting` gives the pane up the
/// responder chain; a plain web view keeps every scroll, so a long message never moved.
final class BodyScrollingWebView: WKWebView {
    private var routing = BodyScrollRouting()

    override func scrollWheel(with event: NSEvent) {
        if routing.scrollsPane(event), let next = nextResponder {
            next.scrollWheel(with: event)
        } else {
            super.scrollWheel(with: event)
        }
    }
}

/// Applies `BodyPolicy` to every navigation and reports the content's height after each load.
final class BodyNavigationDelegate: NSObject, WKNavigationDelegate {
    private let openLink: (URL) -> Void
    var onHeight: ((CGFloat) -> Void)?
    /// Called when a load finishes (tests wait on it).
    var onFinish: (() -> Void)?
    private var initialLoadPending = false

    init(openLink: @escaping (URL) -> Void) {
        self.openLink = openLink
    }

    func expectInitialLoad() {
        initialLoadPending = true
    }

    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction) async -> WKNavigationActionPolicy {
        let url = action.request.url ?? URL(string: "about:invalid")!
        let decision = BodyPolicy.decide(
            url: url, isLinkActivation: action.navigationType == .linkActivated,
            isInitialLoad: initialLoadPending && action.targetFrame?.isMainFrame == true)
        switch decision {
        case .allow:
            initialLoadPending = false
            return .allow
        case .openExternally(let target):
            openLink(target)
            return .cancel
        case .cancel:
            return .cancel
        }
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        onFinish?()
        // App-injected script still runs with page scripts off; it only measures the page.
        webView.evaluateJavaScript("document.documentElement.scrollHeight", in: nil, in: .defaultClient) { [weak self] result in
            if case .success(let value) = result, let height = value as? Double {
                self?.onHeight?(CGFloat(height))
            }
        }
    }
}

/// The AppKit web view behind `MessageBodyView`. It loads again when the body, the parts its images
/// come from, its remote content or the way it is drawn changes, and keeps its place in the view
/// tree while it does.
private struct BodyWebView: NSViewRepresentable {
    let document: ExactHTML
    let inline: [InlinePart]
    let drawing: BodyDrawing
    let remote: RemoteContent
    let openLink: (URL) -> Void
    @Binding var height: CGFloat

    func makeCoordinator() -> Coordinator {
        Coordinator(delegate: BodyNavigationDelegate(openLink: openLink))
    }

    func makeNSView(context: Context) -> WKWebView {
        let webView = BodyWebKit.makeWebView()
        context.coordinator.delegate.onHeight = { value in height = max(value, 20) }
        return webView
    }

    func updateNSView(_ webView: WKWebView, context: Context) {
        let appearance = BodyWebKit.appearance(for: drawing)
        if webView.appearance?.name != appearance?.name { webView.appearance = appearance }
        let wanted = Coordinator.Loaded(document: document, inline: inline, drawing: drawing, remote: remote)
        guard context.coordinator.loaded != wanted else { return }
        context.coordinator.loaded = wanted
        let delegate = context.coordinator.delegate
        Task { try? await BodyWebKit.load(document.html, drawn: drawing, remote: remote, inline: inline, in: webView, delegate: delegate) }
    }

    final class Coordinator {
        /// What the web view last loaded, the document by its bytes (`ExactHTML`).
        struct Loaded: Equatable {
            let document: ExactHTML
            let inline: [InlinePart]
            let drawing: BodyDrawing
            let remote: RemoteContent
        }

        let delegate: BodyNavigationDelegate
        var loaded: Loaded?

        init(delegate: BodyNavigationDelegate) {
            self.delegate = delegate
        }
    }
}
