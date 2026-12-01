import Foundation

/// What a message body may do (spec section 6; task 1.8): no page scripts, no loads from
/// anywhere but `data:`, and links open in the default browser. Three locks, each enough alone:
/// scripts off in the web view, this Content-Security-Policy, and a content rule list that
/// blocks every URL.
enum BodyPolicy {
    static let contentSecurityPolicy = "default-src 'none'; img-src data:; style-src 'unsafe-inline'"

    /// WebKit content rules: block everything, then allow `data:` and the empty start page.
    static let ruleListJSON = """
        [
          {"trigger": {"url-filter": ".*"}, "action": {"type": "block"}},
          {"trigger": {"url-filter": "^data:"}, "action": {"type": "ignore-previous-rules"}},
          {"trigger": {"url-filter": "^about:blank$"}, "action": {"type": "ignore-previous-rules"}}
        ]
        """

    enum Decision: Equatable {
        case allow
        case openExternally(URL)
        case cancel
    }

    /// The empty start page loads; a link the person clicks opens outside if it is http, https
    /// or mailto; every other navigation is cancelled (refreshes, frames, forms, scripts).
    static func decide(url: URL, isLinkActivation: Bool, isInitialLoad: Bool) -> Decision {
        if isInitialLoad, url.absoluteString == "about:blank" { return .allow }
        if isLinkActivation, let scheme = url.scheme?.lowercased(), ["http", "https", "mailto"].contains(scheme) {
            return .openExternally(url)
        }
        return .cancel
    }

    /// The body with the security policy as the first element of its head, so it covers
    /// everything that follows.
    static func document(for html: String) -> String {
        let meta = "<meta http-equiv=\"Content-Security-Policy\" content=\"\(contentSecurityPolicy)\">"
        if let head = html.range(of: "<head(\\s[^>]*)?>", options: [.regularExpression, .caseInsensitive]) {
            return html.replacingCharacters(in: head, with: html[head] + meta)
        }
        return "<head>" + meta + "</head>" + html
    }
}
