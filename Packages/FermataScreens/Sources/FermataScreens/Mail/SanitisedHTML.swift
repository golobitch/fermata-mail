import Foundation

/// Reads sanitised message HTML without an HTML library, as a browser's tokenizer reads it (HTML,
/// section 13.2.5; dark mode, DM1 and DM5): each start tag with its attributes, each end tag, and
/// the text of each `<style>` block, in document order. Text and comments are passed over. The
/// reader works on UTF-8 bytes, since every byte that decides where markup starts and ends is ASCII
/// and a store holds thousands of bodies.
///
/// It follows the tokenizer wherever that decides where markup starts and ends: comments (`<!-->`
/// and `<!--->` included, ending at `-->` or `--!>`), bogus comments (`<?`, `<!` without `--`,
/// `</` and a character that is not a letter, each to the first `>`, as Outlook's `<![if …]>`
/// and `<?xml:namespace … />` are), DOCTYPE, quoted values holding `>`, end tags with attributes,
/// and the elements whose content is text up to their own end tag. A tag's name runs from its
/// letter to whitespace, "/" or ">", so `<scriptä>` is the unknown element the sanitiser kept.
/// After an element whose reading depends on the tree builder or on scripting (`script`,
/// `noscript`, `plaintext`, `select`, `svg` and the like), the walk is not followed: `read` reads
/// on as best it can and `rewrite` gives nil. `rewrite` changes tags and style sheets in place and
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

        /// The names in the `class` attribute, split at HTML's whitespace alone, by code point.
        var classes: [Substring] {
            attributes["class"]?.unicodeScalars.split(whereSeparator: { [" ", "\t", "\n", "\r", "\u{0C}"].contains($0) }).map { Substring($0) } ?? []
        }
    }

    /// Each start tag and style sheet, in order. Whether the walk followed the whole document as
    /// the browser reads it.
    @discardableResult
    static func read(_ html: String, tag visitTag: (Tag) -> Void, styleSheet visitStyleSheet: (String) -> Void) -> Bool {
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
    /// Every other byte is kept as it is. Nil if the walk can't follow the document as the browser
    /// reads it.
    static func rewrite(_ html: String, tag: (Tag, _ source: String) -> String?, endTag: (String) -> Void,
                        styleSheet: (String) -> String?) -> String? {
        let bytes = Array(html.utf8)
        var result: [UInt8] = []
        result.reserveCapacity(bytes.count + bytes.count / 8)
        var copied = 0
        let followed = walk(bytes) { piece, range in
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
        guard followed else { return nil }
        result += bytes[copied...]
        return String(decoding: result, as: UTF8.self)
    }

    /// An attribute of a start tag as written.
    struct WrittenAttribute {
        /// Lower-cased.
        let name: String
        /// As written between its quotes, still encoded; nil for a bare name.
        let value: String?
        /// Whether the value is in double quotes, as the sanitiser writes every value.
        let isDoubleQuoted: Bool
    }

    /// A start tag's attributes in order.
    static func attributes(ofStartTag source: String) -> [WrittenAttribute] {
        let bytes = Array(source.utf8)
        guard bytes.first == ascii("<"), let read = readTag(bytes, nameStart: 1) else { return [] }
        return read.attributes.map { WrittenAttribute(name: $0.name, value: $0.value, isDoubleQuoted: $0.quote == ascii("\"")) }
    }

    /// The start tag `source` with each named attribute's value set: the first of that name takes
    /// the new value, in double quotes, or the attribute is added straight after the tag's name, so
    /// nothing written can join what ends the tag; nil removes every attribute of that name, a
    /// space left where the next would otherwise run on from what came before. Every other byte
    /// is kept: the tag's name, its other attributes and their spacing. Nil if a value holds a
    /// double quote, which would end it early.
    static func editing(_ source: String, _ edits: [(name: String, value: String?)]) -> String? {
        let bytes = Array(source.utf8)
        guard bytes.first == ascii("<"), let read = readTag(bytes, nameStart: 1) else { return nil }
        var changes: [(range: Range<Int>, bytes: [UInt8])] = []
        var added: [UInt8] = []
        for edit in edits {
            let spans = read.attributes.filter { $0.name == edit.name }
            guard let value = edit.value else {
                changes += spans.map { span in
                    (span.whole, span.whole.upperBound < bytes.count && !endsName(bytes[span.whole.upperBound]) ? [ascii(" ")] : [])
                }
                continue
            }
            guard !value.utf8.contains(ascii("\"")) else { return nil }
            let written = Array(("=\"" + value + "\"").utf8)
            if let first = spans.first {
                changes.append((first.afterName, written))
            } else {
                added += Array(" \(edit.name)".utf8) + written
            }
        }
        var result = bytes
        if !added.isEmpty { changes.append((read.nameEnd..<read.nameEnd, added)) }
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

    /// Elements whose content a browser reads as text up to their own end tag, the tree builder
    /// switching the tokenizer for each (RAWTEXT and RCDATA).
    private static let holdingText: Set<String> = ["style", "title", "textarea", "xmp", "script", "iframe", "noembed", "noframes"]

    /// Elements after which the walk can't say how the browser reads what follows: script data
    /// has states of its own, `noscript` depends on scripting, `plaintext` takes the rest as text,
    /// `select` and `frameset` drop start tags that would switch the tokenizer, and foreign
    /// content reads CDATA. The sanitiser takes most of them out.
    private static let notFollowed: Set<String> = [
        "script", "iframe", "noembed", "noframes", "noscript", "plaintext", "select", "frameset", "svg", "math",
    ]

    /// Each start tag, end tag and style sheet, with the bytes it spans; whether every one was
    /// read as the browser reads it.
    private static func walk(_ bytes: [UInt8], visit: (Piece, Range<Int>) -> Void) -> Bool {
        var followed = true
        var index = 0
        while let open = bytes[index...].firstIndex(of: ascii("<")) {
            index = open + 1
            guard index < bytes.count else { break }
            switch bytes[index] {
            case ascii("!"):
                if bytes[(index + 1)...].starts(with: Array("--".utf8)) {
                    index = commentEnd(bytes, open: open)
                } else {
                    // DOCTYPE, CDATA outside foreign content and every other bogus comment.
                    index = after(ascii(">"), in: bytes, from: index + 1)
                }
            case ascii("?"):
                index = after(ascii(">"), in: bytes, from: index)
            case ascii("/"):
                let nameStart = index + 1
                guard nameStart < bytes.count else { return followed }
                if bytes[nameStart] == ascii(">") {
                    index = nameStart + 1
                } else if isLetter(bytes[nameStart]) {
                    // An end tag at the end of the document is dropped.
                    guard let read = readTag(bytes, nameStart: nameStart) else { return followed }
                    visit(.endTag(name: read.name), open..<read.end)
                    index = read.end
                } else {
                    index = after(ascii(">"), in: bytes, from: nameStart)
                }
            case let byte where isLetter(byte):
                // A start tag at the end of the document is dropped.
                guard let read = readTag(bytes, nameStart: index) else { return followed }
                var written: [String: String] = [:]
                for attribute in read.attributes where written[attribute.name] == nil {
                    written[attribute.name] = attribute.value ?? ""
                }
                visit(.startTag(Tag(name: read.name, attributes: written.mapValues(HTMLReferences.decoded), written: written)), open..<read.end)
                index = read.end
                if notFollowed.contains(read.name) { followed = false }
                if read.name == "plaintext" { return false }
                if holdingText.contains(read.name) {
                    let close = textEnd(bytes, name: read.name, from: index)
                    if read.name == "style" {
                        visit(.styleSheet(String(decoding: bytes[index..<close], as: UTF8.self)), index..<close)
                    }
                    index = close
                }
            default:
                // "<" and what follows it are text.
                break
            }
        }
        return followed
    }

    /// Just after the comment opened by the "<!--" at `open`: at `-->` or `--!>`, or at once for
    /// `<!-->` and `<!--->`; else at the end.
    private static func commentEnd(_ bytes: [UInt8], open: Int) -> Int {
        let body = open + 4
        let (dash, bang, close) = (ascii("-"), ascii("!"), ascii(">"))
        if body < bytes.count, bytes[body] == close { return body + 1 }
        if body + 1 < bytes.count, bytes[body] == dash, bytes[body + 1] == close { return body + 2 }
        var index = body
        while index + 2 < bytes.count {
            if bytes[index] == dash, bytes[index + 1] == dash {
                if bytes[index + 2] == close { return index + 3 }
                if index + 3 < bytes.count, bytes[index + 2] == bang, bytes[index + 3] == close { return index + 4 }
            }
            index += 1
        }
        return bytes.count
    }

    /// Where the text of the element `name` ends: at its end tag, "</" and the name in any case
    /// followed by whitespace, "/" or ">"; else at the end.
    private static func textEnd(_ bytes: [UInt8], name: String, from start: Int) -> Int {
        let close = Array(("</" + name).utf8)
        var index = start
        while let found = find(close, in: bytes, from: index, ignoringCase: true) {
            let after = found + close.count
            if after < bytes.count, endsName(bytes[after]) { return found }
            index = found + 1
        }
        return bytes.count
    }

    /// Just after the first `byte` from `start`, or the end.
    private static func after(_ byte: UInt8, in bytes: [UInt8], from start: Int) -> Int {
        guard start < bytes.count else { return bytes.count }
        return bytes[start...].firstIndex(of: byte).map { $0 + 1 } ?? bytes.count
    }

    /// One attribute as written: its name, its value between any quotes (nil for a bare name) and
    /// the quote, the bytes after the name that hold `=` and the value, and the bytes of the whole
    /// attribute with the whitespace before it.
    private struct Attribute {
        let name: String
        let value: String?
        let quote: UInt8?
        let afterName: Range<Int>
        let whole: Range<Int>
    }

    private struct ReadTag {
        let name: String
        let nameEnd: Int
        let attributes: [Attribute]
        /// Just after its ">".
        let end: Int
    }

    /// A tag whose name begins at `nameStart`, read through the tokenizer's tag states: its name,
    /// its attributes and where it ends. Nil if the document ends inside it, as the browser then
    /// drops it.
    private static func readTag(_ bytes: [UInt8], nameStart: Int) -> ReadTag? {
        let (slash, close, equals) = (ascii("/"), ascii(">"), ascii("="))
        var index = nameStart
        while index < bytes.count, !endsName(bytes[index]) { index += 1 }
        let name = lowercased(bytes[nameStart..<index])
        let nameEnd = index
        var attributes: [Attribute] = []
        while true {
            // Before an attribute's name: whitespace, and "/" unless it closes the tag.
            let wholeStart = index
            while index < bytes.count, isSpace(bytes[index]) || (bytes[index] == slash && index + 1 < bytes.count && bytes[index + 1] != close) {
                index += 1
            }
            guard index < bytes.count else { return nil }
            if bytes[index] == slash {
                guard index + 1 < bytes.count else { return nil }
                return ReadTag(name: name, nameEnd: nameEnd, attributes: attributes, end: index + 2)
            }
            if bytes[index] == close { return ReadTag(name: name, nameEnd: nameEnd, attributes: attributes, end: index + 1) }
            // The name: its first character whatever it is, "=" included, then up to whitespace,
            // "/", ">" or "=".
            let attributeStart = index
            index += 1
            while index < bytes.count, !isSpace(bytes[index]), ![slash, close, equals].contains(bytes[index]) { index += 1 }
            let attributeEnd = index
            var probe = index
            while probe < bytes.count, isSpace(bytes[probe]) { probe += 1 }
            var value: String?
            var quote: UInt8?
            if probe < bytes.count, bytes[probe] == equals {
                index = probe + 1
                while index < bytes.count, isSpace(bytes[index]) { index += 1 }
                guard index < bytes.count else { return nil }
                if bytes[index] == ascii("\"") || bytes[index] == ascii("'") {
                    let mark = bytes[index]
                    guard let end = bytes[(index + 1)...].firstIndex(of: mark) else { return nil }
                    value = String(decoding: bytes[(index + 1)..<end], as: UTF8.self)
                    quote = mark
                    index = end + 1
                } else if bytes[index] == close {
                    value = ""
                } else {
                    let valueStart = index
                    while index < bytes.count, !isSpace(bytes[index]), bytes[index] != close { index += 1 }
                    value = String(decoding: bytes[valueStart..<index], as: UTF8.self)
                }
            } else {
                index = attributeEnd
            }
            attributes.append(Attribute(name: lowercased(bytes[attributeStart..<attributeEnd]), value: value, quote: quote,
                                        afterName: attributeEnd..<index, whole: wholeStart..<index))
        }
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
        /// Whether the value holds an escape, which may stand for a character the value's own
        /// syntax would read otherwise (`\23` is a name's "#", not a hash).
        var hasEscape = false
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
        let all = declarations.filter { CSSText.same($0.property, property) }
        return all.last(where: \.important) ?? all.last
    }

    /// A value's parts, split at CSS's whitespace, commas and slashes outside brackets: "url(a b)
    /// #FFF" is two parts.
    static func tokens(_ value: String) -> [String] {
        split(value, at: [" ", "\t", "\n", "\r", "\u{0C}", ",", "/"]).map(CSSText.trimmed).filter { !$0.isEmpty }
    }

    /// A sheet's rules as CSS reads them: each at-rule's prelude and each style rule's selectors,
    /// in order. Two sheets with the same outline have the same rules in the same places, whatever
    /// their blocks hold.
    static func outline(of sheet: String) -> [String] {
        var outline: [String] = []
        read(sheet: sheet, rule: { selectors, _ in outline.append("rule " + selectors) }, condition: { outline.append("condition " + $0) })
        return outline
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

    /// `text` cut at each separator that is outside brackets and quotes, by code point: CR LF is two
    /// separators, and U+037E is not ";".
    static func split(_ text: String, at separators: Set<Unicode.Scalar>) -> [String] {
        var parts: [String] = []
        var current = String.UnicodeScalarView()
        var depth = 0
        var quote: Unicode.Scalar?
        for character in text.unicodeScalars {
            if let open = quote {
                if character == open { quote = nil }
            } else if character == "\"" || character == "'" {
                quote = character
            } else if character == "(" {
                depth += 1
            } else if character == ")" {
                depth = max(0, depth - 1)
            } else if depth == 0, separators.contains(character) {
                parts.append(String(current))
                current = String.UnicodeScalarView()
                continue
            }
            current.append(character)
        }
        parts.append(String(current))
        return parts
    }
}
