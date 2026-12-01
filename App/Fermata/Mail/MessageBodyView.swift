import AppKit
import SwiftUI
import WebKit

/// A message's sanitised HTML (task 1.8), as tall as its content so it scrolls with the
/// reading pane. Links open in the default browser.
struct MessageBodyView: View {
    let html: String
    let openLink: (URL) -> Void
    @State private var height: CGFloat = 120

    var body: some View {
        BodyWebView(html: html, openLink: openLink, height: $height)
            .frame(height: height)
    }
}

/// Builds and loads web views for message bodies, with every lock from `BodyPolicy` on.
enum BodyWebKit {
    private static var ruleList: WKContentRuleList?

    /// A web view with page scripts off and no stored website data. Tests add scheme handlers.
    static func makeWebView(schemeHandlers: [String: any WKURLSchemeHandler] = [:]) -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        configuration.defaultWebpagePreferences.allowsContentJavaScript = false
        for (scheme, handler) in schemeHandlers {
            configuration.setURLSchemeHandler(handler, forURLScheme: scheme)
        }
        return WKWebView(frame: .zero, configuration: configuration)
    }

    /// Adds the blocking rule list, then loads the body with the security policy in its head.
    static func load(_ html: String, in webView: WKWebView, delegate: BodyNavigationDelegate) async throws {
        let rules = try await compiledRuleList()
        let content = webView.configuration.userContentController
        content.removeAllContentRuleLists()
        content.add(rules)
        webView.navigationDelegate = delegate
        delegate.expectInitialLoad()
        webView.loadHTMLString(BodyPolicy.document(for: html), baseURL: nil)
    }

    private static func compiledRuleList() async throws -> WKContentRuleList {
        if let ruleList { return ruleList }
        guard let compiled = try await WKContentRuleListStore.default().compileContentRuleList(
            forIdentifier: "fermata-message-body", encodedContentRuleList: BodyPolicy.ruleListJSON)
        else { throw URLError(.cannotParseResponse) }
        ruleList = compiled
        return compiled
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

/// The AppKit web view behind `MessageBodyView`.
private struct BodyWebView: NSViewRepresentable {
    let html: String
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
        guard context.coordinator.loadedHTML != html else { return }
        context.coordinator.loadedHTML = html
        let delegate = context.coordinator.delegate
        Task { try? await BodyWebKit.load(html, in: webView, delegate: delegate) }
    }

    final class Coordinator {
        let delegate: BodyNavigationDelegate
        var loadedHTML: String?

        init(delegate: BodyNavigationDelegate) {
            self.delegate = delegate
        }
    }
}
