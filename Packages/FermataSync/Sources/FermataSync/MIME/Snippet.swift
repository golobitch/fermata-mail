import Foundation

/// The line under a message's subject in the list: its opening words, without quoted replies
/// or the signature.
enum Snippet {
    static let length = 200

    static func make(from text: String) -> String {
        var words: [String] = []
        for line in text.split(separator: "\n", omittingEmptySubsequences: false) {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if line == "-- " || trimmed == "--" { break }
            if trimmed.hasPrefix(">") || trimmed.isEmpty { continue }
            words.append(contentsOf: trimmed.split(whereSeparator: \.isWhitespace).map(String.init))
        }
        let joined = words.joined(separator: " ")
        return joined.count > length ? String(joined.prefix(length)) : joined
    }
}

/// Readable text from HTML, for messages with no plain-text part: tags dropped, blocks become
/// paragraphs, script and style content dropped, entities decoded.
enum HTMLText {
    static let blocks: Set<String> = ["p", "div", "li", "tr", "h1", "h2", "h3", "h4", "h5", "h6", "blockquote", "table", "ul", "ol"]

    /// One pass over the markup, so a sender's unclosed tags cost no more than closed ones (RF-4).
    static func plainText(from html: String) -> String {
        let scalars = Array(html.unicodeScalars)
        var output = String.UnicodeScalarView()
        var index = 0
        while index < scalars.count {
            guard scalars[index] == "<" else {
                output.append(scalars[index])
                index += 1
                continue
            }
            // No ">" further on means none for any later "<" either: the rest is text.
            guard let close = scalars[(index + 1)...].firstIndex(of: ">") else {
                output.append(contentsOf: scalars[index...])
                break
            }
            let (name, isClosing) = tagName(scalars[(index + 1)..<close])
            index = close + 1
            if !isClosing, name == "script" || name == "style" {
                index = end(of: name, in: scalars, from: index)
            } else if name == "br" {
                output.append("\n")
            } else if blocks.contains(name) {
                output.append(contentsOf: "\n\n".unicodeScalars)
            }
        }
        let text = decodeEntities(String(output))
        let lines = text.split(separator: "\n", omittingEmptySubsequences: false).map {
            $0.split(whereSeparator: { $0 == " " || $0 == "\t" }).joined(separator: " ")
        }
        return lines.joined(separator: "\n")
            .replacing(/\n{3,}/, with: "\n\n")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// A tag's lower-cased name (letters and digits after an optional "/") and whether it closes.
    private static func tagName(_ tag: ArraySlice<Unicode.Scalar>) -> (String, Bool) {
        var rest = tag[...]
        let isClosing = rest.first == "/"
        if isClosing { rest = rest.dropFirst() }
        let name = rest.prefix { $0.properties.isAlphabetic || ("0"..."9").contains($0) }
        return (String(String.UnicodeScalarView(name)).lowercased(), isClosing)
    }

    /// Just past the "</name ... >" that ends a script or style element, or the end of the text
    /// when it never closes. Scans forward only.
    private static func end(of name: String, in scalars: [Unicode.Scalar], from start: Int) -> Int {
        let target = Array(name.unicodeScalars)
        var index = start
        while index + 1 < scalars.count {
            if scalars[index] == "<", scalars[index + 1] == "/" {
                let nameStart = index + 2
                let candidate = scalars[nameStart..<min(nameStart + target.count, scalars.count)]
                let matches = candidate.count == target.count
                    && zip(candidate, target).allSatisfy { String($0.0).lowercased() == String($0.1) }
                let after = nameStart + target.count
                if matches, after >= scalars.count || !(scalars[after].properties.isAlphabetic || ("0"..."9").contains(scalars[after])) {
                    guard let close = scalars[after...].firstIndex(of: ">") else { return scalars.count }
                    return close + 1
                }
            }
            index += 1
        }
        return scalars.count
    }

    static func decodeEntities(_ text: String) -> String {
        let named = ["nbsp": " ", "amp": "&", "lt": "<", "gt": ">", "quot": "\"", "apos": "'", "#39": "'"]
        return text.replacing(/&(#x[0-9a-fA-F]+|#[0-9]+|[a-zA-Z]+);/) { match in
            let entity = String(match.output.1)
            if let value = named[entity.lowercased()] { return value }
            if entity.hasPrefix("#x"), let code = UInt32(entity.dropFirst(2), radix: 16), let scalar = Unicode.Scalar(code) {
                return String(Character(scalar))
            }
            if entity.hasPrefix("#"), let code = UInt32(entity.dropFirst()), let scalar = Unicode.Scalar(code) {
                return String(Character(scalar))
            }
            return String(match.output.0)
        }
    }
}
