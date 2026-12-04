import FermataSync
import Foundation

/// What a message body may do (spec section 6; task 1.8): no page scripts, no loads from
/// anywhere but `data:`, and links open in the default browser. Three locks, each enough alone:
/// scripts off in the web view, this Content-Security-Policy, and a content rule list that
/// blocks every URL.
/// Whether a message's remote images may load (task 2.7). Nothing else ever loads.
public enum RemoteContent: Equatable, Sendable {
    case blocked, allowed
}

public enum BodyPolicy {
    static let contentSecurityPolicy = contentSecurityPolicy(.blocked)

    /// Images from `imageSchemes` (https in the app) load only when remote content is allowed;
    /// scripts, frames, fonts, media and stylesheets never do (plan call 9).
    static func contentSecurityPolicy(_ remote: RemoteContent, imageSchemes: [String] = ["https"]) -> String {
        let images = remote == .allowed ? " " + imageSchemes.map { "\($0):" }.joined(separator: " ") : ""
        return "default-src 'none'; img-src data:\(images); style-src 'unsafe-inline'"
    }

    static let ruleListJSON = ruleListJSON(.blocked)

    /// WebKit content rules: block everything, then allow `data:`, the empty start page, and,
    /// when remote content is allowed, images from `imageSchemes`.
    public static func ruleListJSON(_ remote: RemoteContent, imageSchemes: [String] = ["https"]) -> String {
        var rules = [
            #"{"trigger": {"url-filter": ".*"}, "action": {"type": "block"}}"#,
            #"{"trigger": {"url-filter": "^data:"}, "action": {"type": "ignore-previous-rules"}}"#,
            #"{"trigger": {"url-filter": "^about:blank$"}, "action": {"type": "ignore-previous-rules"}}"#,
        ]
        if remote == .allowed {
            let schemes = imageSchemes.joined(separator: "|")
            rules.append(#"{"trigger": {"url-filter": "^(\#(schemes))://", "resource-type": ["image"]}, "action": {"type": "ignore-previous-rules"}}"#)
        }
        return "[\n" + rules.joined(separator: ",\n") + "\n]"
    }

    public enum Decision: Equatable {
        case allow
        case openExternally(URL)
        case cancel
    }

    /// The empty start page loads; a link the person clicks opens outside if it is http, https
    /// or mailto; every other navigation is cancelled (refreshes, frames, forms, scripts).
    public static func decide(url: URL, isLinkActivation: Bool, isInitialLoad: Bool) -> Decision {
        if isInitialLoad, url.absoluteString == "about:blank" { return .allow }
        if isLinkActivation, let scheme = url.scheme?.lowercased(), ["http", "https", "mailto"].contains(scheme) {
            return .openExternally(url)
        }
        return .cancel
    }

    /// The body with the security policy as the document's very first element (task 2.7): a
    /// meta before anything else starts the head, so WebKit applies it whatever the message
    /// puts first. DNS prefetching is off as well, so a link's host isn't looked up.
    ///
    /// Dark mode (DM5): drawn `.light`, the document is the one shown before dark mode, byte for
    /// byte. A darkened body is rewritten and shown with `BodyDarkening`'s style sheet after the
    /// two metas. An email's own dark version is not rewritten, but the page it is shown on says,
    /// right after the policy, that it supports dark, so what the email leaves alone (the canvas,
    /// the margin round the body, text with no colour) is drawn dark too. If the email says which
    /// schemes it supports itself, its word stands and nothing is added. The box for a blocked
    /// image takes the image box's values for the appearance the body is drawn in. Nothing else
    /// changes, the policy included. A body drawn darkened that darkening can't read as the
    /// browser does is shown in its own colours instead (DM5 fix round 2).
    public static func document(for html: String, drawn: BodyDrawing = .light, remote: RemoteContent = .blocked,
                                imageSchemes: [String] = ["https"], inline: [InlinePart] = []) -> String {
        let darkened = drawn == .darkened ? BodyDarkening.darkened(html) : nil
        let drawing = drawn == .darkened && darkened == nil ? .ownColours : drawn
        let sent = darkened ?? html
        let body = inliningImages(in: sent, parts: inline)
        let pageSupportsDark = drawing == .ownDark && !BodyLookRule.saysItsColourSchemes(ofSanitisedHTML: html)
        return "<meta http-equiv=\"Content-Security-Policy\" content=\"\(contentSecurityPolicy(remote, imageSchemes: imageSchemes))\">"
            + (pageSupportsDark ? supportsDark : "")
            + "<meta http-equiv=\"x-dns-prefetch-control\" content=\"off\">"
            + (drawing == .darkened ? BodyDarkening.styleSheet : "")
            + (remote == .blocked ? placeholderStyle(in: drawing.appearance) + withoutRemoteImages(body) : body)
    }

    /// The page an email's own dark version is shown on supports light and dark, so in a dark
    /// window WebKit draws its canvas and default text dark (DM5).
    static let supportsDark = "<meta name=\"color-scheme\" content=\"light dark\">"

    /// Task 2.7a: each `cid:` source naming one of the message's own image parts becomes a
    /// `data:` URL, so showing it loads nothing. SVG is never inlined; an unknown `cid:` is
    /// left for the blocked-image rule (2.7b).
    public static func inliningImages(in html: String, parts: [InlinePart]) -> String {
        let usable = parts.filter { $0.mimeType.hasPrefix("image/") && $0.mimeType != "image/svg+xml" }
        guard !usable.isEmpty, html.range(of: "cid:", options: .caseInsensitive) != nil else { return html }
        var result = html
        for part in usable {
            let url = "data:\(part.mimeType);base64,\(part.data.base64EncodedString())"
            result = result.replacing(
                try! Regex("src=\"cid:\(NSRegularExpression.escapedPattern(for: part.contentID))\"").ignoresCase(),
                with: "src=\"\(url)\"")
        }
        return result
    }

    /// Task 2.7b: a blocked image never draws as a broken one. An image that states a width
    /// and a height of at least 2 px becomes a light box of that size holding its alt text;
    /// any other (a tracking pixel, an unsized banner) goes. Images carried in the message
    /// (`data:`) stay. The sanitiser has already written every attribute in double quotes.
    static func withoutRemoteImages(_ html: String) -> String {
        var result = ""
        var rest = html[...]
        while let tag = rest.range(of: #"<img\b[^>]*>"#, options: [.regularExpression, .caseInsensitive]) {
            result += rest[..<tag.lowerBound]
            let element = String(rest[tag])
            rest = rest[tag.upperBound...]
            let attributes = imageAttributes(element)
            if attributes["src"]?.lowercased().hasPrefix("data:") == true {
                result += element
                continue
            }
            guard let width = attributes["width"].flatMap(pixels), let height = attributes["height"].flatMap(pixels),
                width >= 2, height >= 2
            else { continue }
            result += "<span class=\"fermata-placeholder\" style=\"width:\(width)px;height:\(height)px\">\(attributes["alt"] ?? "")</span>"
        }
        return result + rest
    }

    /// The box's colours are the palette's `imageBox`, `imageBoxEdge` and `imageBoxText`.
    private static func placeholderStyle(in appearance: Appearance) -> String {
        """
        <style>.fermata-placeholder{display:inline-block;box-sizing:border-box;overflow:hidden;vertical-align:middle;\
        background:\(PaletteColour.imageBox.value(in: appearance).cssHex);\
        border:1px solid \(PaletteColour.imageBoxEdge.value(in: appearance).cssHex);\
        border-radius:3px;color:\(PaletteColour.imageBoxText.value(in: appearance).cssHex);font:12px -apple-system,sans-serif;\
        padding:2px 4px}</style>
        """
    }

    private static func imageAttributes(_ element: String) -> [String: String] {
        var attributes: [String: String] = [:]
        for match in element.matches(of: /([A-Za-z][\w:-]*)="([^"]*)"/) {
            attributes[String(match.1).lowercased()] = String(match.2)
        }
        return attributes
    }

    /// "120" or "120px" as whole pixels; percentages and other units don't count.
    private static func pixels(_ value: String) -> Int? {
        Int(value.trimmingCharacters(in: .whitespaces).replacing("px", with: ""))
    }
}
