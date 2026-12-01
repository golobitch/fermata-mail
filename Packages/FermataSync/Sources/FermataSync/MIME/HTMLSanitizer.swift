/// Takes active content out of message HTML (task 1.4). Removed with their content: script,
/// iframe, object, noembed, noframes. Removed as tags (their text stays): form, base, link,
/// embed, noscript, and meta with http-equiv. Every `on…` attribute and `javascript:` or
/// `vbscript:` URL goes. Inline styles and remote image addresses stay: the viewer (task 1.8)
/// blocks every load.
///
/// Raw text (task 2.0d): a browser ends style, textarea, title and xmp at their first end tag,
/// whatever comes before it, so their content is copied to that point as text, with every "<"
/// written as "&lt;" (inside SVG or MathML a style element would otherwise hold markup).
/// Everything after plaintext is text. Whether noscript holds markup depends on the browser's
/// scripting flag, so its tags go and its content is sanitised as markup, which is safe either way.
public enum HTMLSanitizer {
    private static let droppedWithContent: Set<String> = ["script", "iframe", "object", "noembed", "noframes"]
    private static let droppedTags: Set<String> = ["form", "base", "link", "embed", "noscript"]
    private static let rawText: Set<String> = ["style", "textarea", "title", "xmp"]
    private static let urlAttributes: Set<String> = ["href", "src", "action", "formaction", "background", "xlink:href", "poster", "data"]

    public static func sanitize(_ html: String) -> String {
        var output = ""
        var index = html.startIndex
        while index < html.endIndex {
            let character = html[index]
            guard character == "<" else {
                output.append(character)
                index = html.index(after: index)
                continue
            }
            let rest = html[index...]
            if rest.hasPrefix("<!--") {
                index = rest.range(of: "-->")?.upperBound ?? html.endIndex
                continue
            }
            guard let tag = Tag(parsing: rest) else {
                output.append(character)
                index = html.index(after: index)
                continue
            }
            index = tag.end
            if droppedWithContent.contains(tag.name) {
                if !tag.isClosing {
                    index = html[index...].range(of: "</\(tag.name)", options: .caseInsensitive)
                        .flatMap { html[$0.upperBound...].firstIndex(of: ">") }
                        .map { html.index(after: $0) } ?? html.endIndex
                }
                continue
            }
            if droppedTags.contains(tag.name) { continue }
            if tag.name == "meta", tag.attributes.contains(where: { $0.name == "http-equiv" }) { continue }
            if tag.name == "plaintext" {
                guard !tag.isClosing else { continue }
                output += html[index...].replacing("&", with: "&amp;").replacing("<", with: "&lt;")
                return output
            }
            output += tag.serialised(keeping: isSafe)
            if rawText.contains(tag.name), !tag.isClosing {
                let end = endTag(of: tag.name, in: html, from: index) ?? html.endIndex
                output += html[index..<end].replacing("<", with: "&lt;")
                index = end
            }
        }
        return output
    }

    /// Where a raw-text element's content ends: its first end tag that is followed by
    /// whitespace, "/" or ">", as the HTML parsing standard has it.
    private static func endTag(of name: String, in html: String, from start: String.Index) -> String.Index? {
        let delimiters: Set<Unicode.Scalar> = ["\t", "\n", "\u{0C}", "\r", " ", "/", ">"]
        var from = start
        while let found = html[from...].range(of: "</\(name)", options: .caseInsensitive) {
            if found.upperBound < html.endIndex, let next = html[found.upperBound].unicodeScalars.first, delimiters.contains(next) {
                return found.lowerBound
            }
            from = found.upperBound
        }
        return nil
    }

    private static func isSafe(_ attribute: Tag.Attribute) -> Bool {
        if attribute.name.hasPrefix("on") { return false }
        if urlAttributes.contains(attribute.name), let value = attribute.value {
            let compact = value.lowercased().filter { !$0.isWhitespace && !$0.isNewline && $0 != "\0" }
            if compact.hasPrefix("javascript:") || compact.hasPrefix("vbscript:") { return false }
        }
        return true
    }
}

/// One HTML tag: its name, whether it closes, its attributes, and where it ends.
private struct Tag {
    struct Attribute {
        let name: String
        let value: String?
    }

    let name: String
    let isClosing: Bool
    let attributes: [Attribute]
    let end: String.Index

    /// Reads a tag at the start of `text` ("<name …>" or "</name>"); `nil` if it isn't one.
    init?(parsing text: Substring) {
        var index = text.index(after: text.startIndex)
        var closing = false
        if index < text.endIndex, text[index] == "/" {
            closing = true
            index = text.index(after: index)
        }
        let nameStart = index
        while index < text.endIndex, text[index].isLetter || text[index].isNumber || text[index] == "-" || text[index] == ":" {
            index = text.index(after: index)
        }
        guard index > nameStart, text[nameStart].isLetter else { return nil }
        name = text[nameStart..<index].lowercased()
        isClosing = closing

        var attributes: [Attribute] = []
        while index < text.endIndex {
            while index < text.endIndex, text[index].isWhitespace || text[index] == "/" { index = text.index(after: index) }
            guard index < text.endIndex else { break }
            if text[index] == ">" {
                index = text.index(after: index)
                break
            }
            let attributeStart = index
            while index < text.endIndex, !text[index].isWhitespace, !"=>/".contains(text[index]) { index = text.index(after: index) }
            let attributeName = text[attributeStart..<index].lowercased()
            while index < text.endIndex, text[index].isWhitespace { index = text.index(after: index) }
            var value: String?
            if index < text.endIndex, text[index] == "=" {
                index = text.index(after: index)
                while index < text.endIndex, text[index].isWhitespace { index = text.index(after: index) }
                if index < text.endIndex, text[index] == "\"" || text[index] == "'" {
                    let quote = text[index]
                    let valueStart = text.index(after: index)
                    let valueEnd = text[valueStart...].firstIndex(of: quote) ?? text.endIndex
                    value = String(text[valueStart..<valueEnd])
                    index = valueEnd < text.endIndex ? text.index(after: valueEnd) : text.endIndex
                } else {
                    let valueStart = index
                    while index < text.endIndex, !text[index].isWhitespace, text[index] != ">" { index = text.index(after: index) }
                    value = String(text[valueStart..<index])
                }
            }
            if !attributeName.isEmpty { attributes.append(Attribute(name: attributeName, value: value)) }
        }
        self.attributes = attributes
        end = index
    }

    func serialised(keeping keep: (Attribute) -> Bool) -> String {
        if isClosing { return "</\(name)>" }
        var text = "<\(name)"
        for attribute in attributes where keep(attribute) {
            text += " \(attribute.name)"
            if let value = attribute.value { text += "=\"\(value.replacing("\"", with: "&quot;"))\"" }
        }
        return text + ">"
    }
}
