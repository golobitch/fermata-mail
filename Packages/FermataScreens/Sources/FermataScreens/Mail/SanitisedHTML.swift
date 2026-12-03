import Foundation

/// Reads sanitised message HTML without an HTML library, as the sanitiser does (dark mode, DM1):
/// each start tag with its attributes, and the text of each `<style>` block, in document order.
/// Text and comments are passed over. The reader works on UTF-8 bytes, since every byte that
/// matters to it is ASCII and a store holds thousands of bodies. A tag's name is read as a
/// browser's tokenizer reads it, up to whitespace, "/" or ">", so `<scriptä>` is the unknown
/// element the sanitiser kept, not a script. `rewrite` changes tags and style sheets in place and
/// keeps every other byte; `editing` changes a tag's attributes and keeps its name (DM5).
nonisolated enum SanitisedHTML {
    struct Tag {
        /// As written, with ASCII letters lower-cased, as a browser reads it.
        let name: String
        /// By lower-cased name; the first of a repeated name wins, as in a browser. Values have
        /// quotes and ampersands decoded (the sanitiser writes `"` in a value as `&quot;`).
        let attributes: [String: String]

        subscript(_ attribute: String) -> String? { attributes[attribute] }

        /// The names in the `class` attribute.
        var classes: [Substring] { attributes["class"]?.split(whereSeparator: \.isWhitespace) ?? [] }
    }

    static func read(_ html: String, tag visitTag: (Tag) -> Void, styleSheet visitStyleSheet: (String) -> Void) {
        walk(Array(html.utf8)) { piece, _ in
            switch piece {
            case .startTag(let tag): visitTag(tag)
            case .endTag: break
            case .styleSheet(let sheet): visitStyleSheet(sheet)
            }
        }
    }

    /// The document with each start tag `tag` returns text for, and each style sheet `styleSheet`
    /// returns text for, replaced by that text; nil keeps it. `tag` gets the tag as read and as
    /// written; `endTag` hears each end tag's name, so the caller can tell which elements are open.
    /// Every other byte is kept as it is.
    static func rewrite(_ html: String, tag: (Tag, _ source: String) -> String?, endTag: (String) -> Void,
                        styleSheet: (String) -> String?) -> String {
        let bytes = Array(html.utf8)
        var result: [UInt8] = []
        result.reserveCapacity(bytes.count + bytes.count / 8)
        var copied = 0
        walk(bytes) { piece, range in
            let replacement: String?
            switch piece {
            case .startTag(let parsed):
                replacement = tag(parsed, String(decoding: bytes[range], as: UTF8.self))
            case .endTag(let name):
                endTag(name)
                replacement = nil
            case .styleSheet(let sheet):
                replacement = styleSheet(sheet)
            }
            guard let replacement else { return }
            result += bytes[copied..<range.lowerBound]
            result += replacement.utf8
            copied = range.upperBound
        }
        result += bytes[copied...]
        return String(decoding: result, as: UTF8.self)
    }

    /// A start tag's attributes in order, each value as written between its quotes (still encoded),
    /// nil for a bare name. Names are lower-cased.
    static func attributes(ofStartTag source: String) -> [(name: String, value: String?)] {
        let bytes = Array(source.utf8)
        guard bytes.first == ascii("<") else { return [] }
        return readAttributes(bytes, from: 1).attributes.filter { !$0.name.isEmpty }.map { ($0.name, $0.value) }
    }

    /// The start tag `source` with each named attribute's value set: the first of that name takes
    /// the new value, in double quotes with any double quote in it encoded, or the attribute is
    /// added before the tag's end; nil removes every attribute of that name. Every other byte is
    /// kept: the tag's name, its other attributes and their spacing.
    static func editing(_ source: String, _ edits: [(name: String, value: String?)]) -> String {
        let bytes = Array(source.utf8)
        guard bytes.first == ascii("<") else { return source }
        let read = readAttributes(bytes, from: 1)
        var changes: [(range: Range<Int>, bytes: [UInt8])] = []
        var added: [UInt8] = []
        for edit in edits {
            let spans = read.attributes.filter { $0.name == edit.name }
            guard let value = edit.value else {
                changes += spans.map { ($0.whole, []) }
                continue
            }
            let written = Array(("=\"" + value.replacing("\"", with: "&quot;") + "\"").utf8)
            if let first = spans.first {
                changes.append((first.afterName, written))
            } else {
                added += Array(" \(edit.name)".utf8) + written
            }
        }
        var result = bytes
        if !added.isEmpty {
            let end = read.end > 0 && bytes[read.end - 1] == ascii(">") ? read.end - 1 : read.end
            let insertion = end > 0 && bytes[end - 1] == ascii("/") ? end - 1 : end
            changes.append((insertion..<insertion, added))
        }
        for change in changes.sorted(by: { $0.range.lowerBound > $1.range.lowerBound }) {
            result.replaceSubrange(change.range, with: change.bytes)
        }
        return String(decoding: result, as: UTF8.self)
    }

    enum Piece {
        case startTag(Tag)
        case endTag(name: String)
        case styleSheet(String)
    }

    /// Each start tag, end tag and style sheet, with the bytes it spans.
    private static func walk(_ bytes: [UInt8], visit: (Piece, Range<Int>) -> Void) {
        var index = 0
        while let open = bytes[index...].firstIndex(of: ascii("<")) {
            index = open + 1
            if bytes[index...].starts(with: Array("!--".utf8)) {
                index = find(Array("-->".utf8), in: bytes, from: index).map { $0 + 3 } ?? bytes.count
                continue
            }
            if index + 1 < bytes.count, bytes[index] == ascii("/"), isLetter(bytes[index + 1]) {
                var nameEnd = index + 1
                while nameEnd < bytes.count, !endsName(bytes[nameEnd]) { nameEnd += 1 }
                let close = bytes[nameEnd...].firstIndex(of: ascii(">")).map { $0 + 1 } ?? bytes.count
                visit(.endTag(name: lowercased(bytes[(index + 1)..<nameEnd])), open..<close)
                index = close
                continue
            }
            guard index < bytes.count, isLetter(bytes[index]) else { continue }
            let (tag, end) = readTag(bytes, from: index)
            visit(.startTag(tag), open..<end)
            index = end
            if tag.name == "style" {
                // The sanitiser wrote every "<" inside a style block as "&lt;", so it ends here.
                let close = find(Array("</style".utf8), in: bytes, from: index, ignoringCase: true) ?? bytes.count
                visit(.styleSheet(String(decoding: bytes[index..<close], as: UTF8.self)), index..<close)
                index = close
            }
        }
    }

    /// A start tag whose name begins at `start`, and the index just after it.
    private static func readTag(_ bytes: [UInt8], from start: Int) -> (Tag, end: Int) {
        let read = readAttributes(bytes, from: start)
        var attributes: [String: String] = [:]
        for attribute in read.attributes where !attribute.name.isEmpty && attributes[attribute.name] == nil {
            attributes[attribute.name] = decoded(attribute.value ?? "")
        }
        return (Tag(name: read.name, attributes: attributes), read.end)
    }

    /// One attribute as written: its name, its value between any quotes (nil for a bare name), the
    /// bytes after the name that hold `=` and the value, and the bytes of the whole attribute with
    /// the whitespace before it.
    private struct Attribute {
        let name: String
        let value: String?
        let afterName: Range<Int>
        let whole: Range<Int>
    }

    /// A start tag's name, its attributes as written, and the index just after it. The name runs to
    /// whitespace, "/" or ">", as a browser's tokenizer reads it.
    private static func readAttributes(_ bytes: [UInt8], from start: Int) -> (name: String, attributes: [Attribute], end: Int) {
        var index = start
        while index < bytes.count, !endsName(bytes[index]) { index += 1 }
        let name = lowercased(bytes[start..<index])
        var attributes: [Attribute] = []
        while index < bytes.count {
            let spaceStart = index
            while index < bytes.count, isSpace(bytes[index]) || bytes[index] == ascii("/") { index += 1 }
            guard index < bytes.count else { break }
            if bytes[index] == ascii(">") {
                index += 1
                break
            }
            let nameStart = index
            while index < bytes.count, !isSpace(bytes[index]), !"=>/".utf8.contains(bytes[index]) { index += 1 }
            let nameEnd = index
            while index < bytes.count, isSpace(bytes[index]) { index += 1 }
            var value: String?
            if index < bytes.count, bytes[index] == ascii("=") {
                index += 1
                while index < bytes.count, isSpace(bytes[index]) { index += 1 }
                if index < bytes.count, bytes[index] == ascii("\"") || bytes[index] == ascii("'") {
                    let quote = bytes[index]
                    let valueEnd = bytes[(index + 1)...].firstIndex(of: quote) ?? bytes.count
                    value = String(decoding: bytes[(index + 1)..<valueEnd], as: UTF8.self)
                    index = min(valueEnd + 1, bytes.count)
                } else {
                    let valueStart = index
                    while index < bytes.count, !isSpace(bytes[index]), bytes[index] != ascii(">") { index += 1 }
                    value = String(decoding: bytes[valueStart..<index], as: UTF8.self)
                }
            } else {
                index = nameEnd
            }
            attributes.append(Attribute(name: lowercased(bytes[nameStart..<nameEnd]), value: value,
                                        afterName: nameEnd..<index, whole: spaceStart..<index))
        }
        return (name, attributes, index)
    }

    private static func decoded(_ value: String) -> String {
        guard value.contains("&") else { return value }
        return value.replacing("&quot;", with: "\"").replacing("&#34;", with: "\"").replacing("&apos;", with: "'")
            .replacing("&#39;", with: "'").replacing("&amp;", with: "&")
    }

    private static func find(_ needle: [UInt8], in bytes: [UInt8], from start: Int, ignoringCase: Bool = false) -> Int? {
        guard needle.count <= bytes.count else { return nil }
        var index = start
        while index + needle.count <= bytes.count {
            if needle.indices.allSatisfy({ ignoringCase ? lower(bytes[index + $0]) == lower(needle[$0]) : bytes[index + $0] == needle[$0] }) {
                return index
            }
            index += 1
        }
        return nil
    }

    private static func ascii(_ character: Unicode.Scalar) -> UInt8 { UInt8(character.value) }
    private static func isLetter(_ byte: UInt8) -> Bool { (ascii("a")...ascii("z")).contains(lower(byte)) }
    private static func isSpace(_ byte: UInt8) -> Bool { [0x20, 0x09, 0x0A, 0x0C, 0x0D].contains(byte) }
    /// Whether a tag's name ends before `byte`, as a browser's tokenizer reads it.
    private static func endsName(_ byte: UInt8) -> Bool { isSpace(byte) || byte == ascii("/") || byte == ascii(">") }
    private static func lower(_ byte: UInt8) -> UInt8 { (ascii("A")...ascii("Z")).contains(byte) ? byte + 32 : byte }
    private static func lowercased(_ bytes: ArraySlice<UInt8>) -> String { String(decoding: bytes.map(lower), as: UTF8.self) }
}

/// Reads CSS as mail writes it, enough for the body rule: the declarations of a style attribute
/// or a rule, and the rules of a style sheet.
nonisolated enum CSS {
    struct Declaration {
        /// Lower-cased.
        let property: String
        /// Trimmed, without `!important`.
        let value: String
    }

    /// The declarations in order. A semicolon inside brackets or quotes, as in a `data:` URL,
    /// doesn't end one.
    static func declarations(_ text: String) -> [Declaration] {
        split(text, at: [";"]).compactMap { part in
            guard let colon = part.firstIndex(of: ":") else { return nil }
            let property = part[..<colon].trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            var value = part[part.index(after: colon)...].trimmingCharacters(in: .whitespacesAndNewlines)
            if value.lowercased().hasSuffix("!important") {
                value = String(value.dropLast("!important".count)).trimmingCharacters(in: .whitespaces)
            }
            return property.isEmpty ? nil : Declaration(property: property, value: value)
        }
    }

    /// A value's parts, split at spaces, commas and slashes outside brackets: "url(a b) #FFF" is
    /// two parts.
    static func tokens(_ value: String) -> [String] {
        split(value, at: [" ", "\t", "\n", "\r", "\r\n", ",", "/"]).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    }

    /// Every style rule of a sheet, with its selectors and its declaration block, the rules inside
    /// `@media`, `@supports` and the like included; `condition` gets each of those at-rules'
    /// preludes. `@font-face`, `@page` and other at-rules are passed over. Comments, and the
    /// HTML comment marks Outlook wraps its style sheets in, are ignored.
    static func read(sheet: String, rule: (_ selectors: String, _ block: String) -> Void, condition: (String) -> Void) {
        let bytes = Array(withoutComments(sheet).utf8)
        walkRules(bytes, rule: { selectors, block in rule(selectors, String(decoding: bytes[block], as: UTF8.self)) }, condition: condition)
    }

    /// The sheet with each style rule's declaration block replaced by what `block` returns for it
    /// (nil keeps it), found as `read` finds them, `@media` and the like included. Every other
    /// byte is kept: selectors, at-rules, comments and spacing. `block` gets the block with its
    /// comments blanked out.
    static func rewriting(sheet: String, block: (String) -> String?) -> String {
        let original = Array(sheet.utf8)
        let blanked = withCommentsBlanked(original)
        var result: [UInt8] = []
        var copied = 0
        walkRules(blanked, rule: { _, range in
            guard let replacement = block(String(decoding: blanked[range], as: UTF8.self)) else { return }
            result += original[copied..<range.lowerBound]
            result += replacement.utf8
            copied = range.upperBound
        }, condition: { _ in })
        result += original[copied...]
        return String(decoding: result, as: UTF8.self)
    }

    private static func walkRules(_ bytes: [UInt8], rule: (String, Range<Int>) -> Void, condition: (String) -> Void) {
        var index = 0
        while index < bytes.count {
            readRules(bytes, &index, rule, condition)
        }
    }

    private static let grouping: Set<String> = ["media", "supports", "document", "-moz-document", "container", "layer", "scope"]

    /// Rules up to the end of the enclosing block (or the sheet), leaving `index` after its "}".
    private static func readRules(
        _ bytes: [UInt8], _ index: inout Int, _ rule: (String, Range<Int>) -> Void, _ condition: (String) -> Void
    ) {
        while index < bytes.count {
            let start = index
            while index < bytes.count, !"{;}".utf8.contains(bytes[index]) { index += 1 }
            let prelude = String(decoding: bytes[start..<index], as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
            guard index < bytes.count else { return }
            let delimiter = bytes[index]
            index += 1
            if delimiter == UInt8(ascii: ";") { continue }
            if delimiter == UInt8(ascii: "}") { return }
            if prelude.hasPrefix("@") {
                let name = prelude.dropFirst().prefix { $0.isLetter || $0 == "-" }.lowercased()
                if grouping.contains(name) {
                    condition(prelude)
                    readRules(bytes, &index, rule, condition)
                } else {
                    skipBlock(bytes, &index)
                }
            } else {
                let blockStart = index
                skipBlock(bytes, &index)
                let blockEnd = max(blockStart, index - 1)
                rule(prelude, blockStart..<blockEnd)
            }
        }
    }

    /// Moves `index` past the "}" that closes the block it is in.
    private static func skipBlock(_ bytes: [UInt8], _ index: inout Int) {
        var depth = 1
        while index < bytes.count {
            if bytes[index] == UInt8(ascii: "{") { depth += 1 }
            if bytes[index] == UInt8(ascii: "}") { depth -= 1 }
            index += 1
            if depth == 0 { return }
        }
    }

    private static func withoutComments(_ sheet: String) -> String {
        var text = sheet.replacing(/\/\*[\s\S]*?(\*\/|$)/, with: "")
        for mark in ["&lt;!--", "<!--", "-->"] { text = text.replacing(mark, with: "") }
        return text
    }

    /// The same comments and marks as `withoutComments` takes out, each byte of them a space, so
    /// everything else stays where it was.
    private static func withCommentsBlanked(_ bytes: [UInt8]) -> [UInt8] {
        var blanked = bytes
        let space = UInt8(ascii: " ")
        var index = 0
        scan: while index < blanked.count {
            if blanked[index...].starts(with: "/*".utf8) {
                var end = index + 2
                while end < blanked.count, !blanked[end...].starts(with: "*/".utf8) { end += 1 }
                end = min(end + 2, blanked.count)
                blanked.replaceSubrange(index..<end, with: repeatElement(space, count: end - index))
                index = end
                continue
            }
            for mark in ["&lt;!--", "<!--", "-->"] where blanked[index...].starts(with: mark.utf8) {
                blanked.replaceSubrange(index..<(index + mark.utf8.count), with: repeatElement(space, count: mark.utf8.count))
                index += mark.utf8.count
                continue scan
            }
            index += 1
        }
        return blanked
    }

    /// `text` cut at each separator that is outside brackets and quotes.
    static func split(_ text: String, at separators: Set<Character>) -> [String] {
        var parts: [String] = []
        var current = ""
        var depth = 0
        var quote: Character?
        for character in text {
            if let open = quote {
                if character == open { quote = nil }
            } else if character == "\"" || character == "'" {
                quote = character
            } else if character == "(" {
                depth += 1
            } else if character == ")" {
                depth = max(0, depth - 1)
            } else if depth == 0, separators.contains(character) {
                parts.append(current)
                current = ""
                continue
            }
            current.append(character)
        }
        parts.append(current)
        return parts
    }
}
