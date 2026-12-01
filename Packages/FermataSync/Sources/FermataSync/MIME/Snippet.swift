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
    static func plainText(from html: String) -> String {
        var text = html.replacing(/(?is)<(script|style)\b.*?<\/\1\s*>/, with: "")
        text = text.replacing(/(?i)<br\s*\/?>/, with: "\n")
        text = text.replacing(/(?i)<\/?(p|div|li|tr|h[1-6]|blockquote|table|ul|ol)\b[^>]*>/, with: "\n\n")
        text = text.replacing(/<[^>]*>/, with: "")
        text = decodeEntities(text)
        let lines = text.split(separator: "\n", omittingEmptySubsequences: false).map {
            $0.split(whereSeparator: { $0 == " " || $0 == "\t" }).joined(separator: " ")
        }
        return lines.joined(separator: "\n")
            .replacing(/\n{3,}/, with: "\n\n")
            .trimmingCharacters(in: .whitespacesAndNewlines)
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
