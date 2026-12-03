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
        /// their character references decoded (the sanitiser writes `"` in a value as `&quot;`).
        let attributes: [String: String]
        /// The same values as written, references and all.
        let written: [String: String]

        subscript(_ attribute: String) -> String? { attributes[attribute] }

        /// The declarations of its `style`, as the browser reads them.
        var style: [CSS.Declaration] { CSS.declarations(attribute: written["style"] ?? "") }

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
        var written: [String: String] = [:]
        for attribute in read.attributes where !attribute.name.isEmpty && written[attribute.name] == nil {
            written[attribute.name] = attribute.value ?? ""
        }
        return (Tag(name: read.name, attributes: written.mapValues(HTMLReferences.decoded), written: written), read.end)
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
/// or a rule, and the rules of a style sheet, as a browser reads them (`CSSText`).
nonisolated enum CSS {
    struct Declaration {
        /// Lower-cased, escapes resolved.
        let property: String
        /// Trimmed, without `!important`; comments read as a space, escapes resolved.
        let value: String
        let important: Bool
    }

    /// A rule's declarations in order, as written in a style sheet.
    static func declarations(_ text: String) -> [Declaration] {
        CSSText(text).declarations().map(\.declaration).filter { !$0.property.isEmpty }
    }

    /// A style attribute's declarations, its value as written: character references are decoded
    /// first, as the browser decodes them.
    static func declarations(attribute text: String) -> [Declaration] {
        CSSText(text, references: true).declarations().map(\.declaration).filter { !$0.property.isEmpty }
    }

    /// The declaration of `property` CSS applies: the last important one, else the last.
    static func winning(_ property: String, in declarations: [Declaration]) -> Declaration? {
        let all = declarations.filter { $0.property == property }
        return all.last(where: \.important) ?? all.last
    }

    /// A value's parts, split at spaces, commas and slashes outside brackets: "url(a b) #FFF" is
    /// two parts.
    static func tokens(_ value: String) -> [String] {
        split(value, at: [" ", "\t", "\n", "\r", "\r\n", ",", "/"]).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    }

    /// Every style rule of a sheet, with its selectors and its declaration block as written, the
    /// rules inside `@media`, `@supports` and the like included; `condition` gets each of those
    /// at-rules' preludes. `@font-face`, `@page` and other at-rules are passed over.
    static func read(sheet: String, rule: (_ selectors: String, _ block: String) -> Void, condition: (String) -> Void) {
        let text = CSSText(sheet)
        text.rules({ selectors, block in rule(selectors, text.written(block)) }, condition: condition)
    }

    /// The sheet with each style rule's declaration block replaced by what `block` returns for it
    /// (nil keeps it), found as `read` finds them, `@media` and the like included. Every other
    /// byte is kept: selectors, at-rules, comments and spacing. `block` gets the block as written.
    static func rewriting(sheet: String, block: (String) -> String?) -> String {
        let text = CSSText(sheet)
        var changes: [(range: Range<Int>, text: String)] = []
        text.rules({ _, range in
            if let replacement = block(text.written(range)) { changes.append((range, replacement)) }
        }, condition: { _ in })
        var result = text.bytes
        for change in changes.reversed() { result.replaceSubrange(change.range, with: Array(change.text.utf8)) }
        return String(decoding: result, as: UTF8.self)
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
