import Foundation

/// CSS read as a browser's tokenizer reads it, as far as darkening needs (CSS Syntax 3, section 4;
/// DM5): which characters can end a declaration, a rule or a block, and which can't because they
/// sit in a comment, a string, a `url()` or an escape. A comment reads as a space and an escape as
/// the character it stands for. Each character keeps the bytes it was written as, so a change can
/// be made to the text as written and to nothing else. A style attribute is read after its
/// character references are decoded, as the browser decodes them before CSS sees the value. As
/// HTML does before it decodes any reference, CR LF and CR are read as LF; then, as CSS does
/// before it reads anything, CR LF, CR and FF are read as LF and NUL as U+FFFD (DM5 fix round 4).
/// Names and keywords are matched by code point and ASCII case alone (DM5 fix round 3).
nonisolated struct CSSText {
    struct Character {
        let scalar: Unicode.Scalar
        /// Outside comments, strings, URLs and escapes, so it can end a declaration or a block.
        let delimits: Bool
        /// The bytes it was written as.
        let source: Range<Int>
        /// A comment, read as a space where it separates tokens; a selector reads it as nothing.
        var isComment = false
        /// An escape: a character of a name, whatever it is.
        var isEscape = false
    }

    let characters: [Character]
    /// The text as written.
    let bytes: [UInt8]
    /// Whether the text ends outside any comment, string, URL, escape or bracket, so text added
    /// after it is read on its own.
    let endsClean: Bool
    /// Whether a backslash stands anywhere but inside a quoted string: in a name, a URL, a comment,
    /// or alone. WebKit reads an escape before it decides what a name is, so `u\rl(` starts a URL;
    /// darkening doesn't read names that way (DM5 fix round 4, ruling B). A hex escape of a
    /// character outside ASCII doesn't count, outside a comment: the walk reads it as CSS does
    /// (`Reader.startsWideHexEscape`; round 5, ruling B2).
    let escapesOutsideStrings: Bool

    /// `text` as CSS reads it; a style attribute's value with `references` decoded first.
    init(_ text: String, references: Bool = false) {
        bytes = Array(text.utf8)
        let input = Self.preprocessed(references ? HTMLReferences.decode(text) : HTMLReferences.normalised(text))
        var reader = Reader(input)
        reader.read()
        characters = reader.output
        escapesOutsideStrings = reader.escapesOutsideStrings
        var depth = 0
        for character in characters where character.delimits {
            if "([{".unicodeScalars.contains(character.scalar) { depth += 1 }
            if ")]}".unicodeScalars.contains(character.scalar) { depth = max(0, depth - 1) }
        }
        endsClean = reader.endsClean && depth == 0
    }

    /// The text of the bytes in `range`, as written.
    func written(_ range: Range<Int>) -> String { String(decoding: bytes[range], as: UTF8.self) }

    /// CSS Syntax 3, section 3.3: CR LF, CR and FF as one LF each, written as they were; NUL as
    /// U+FFFD.
    private static func preprocessed(_ input: [(scalar: Unicode.Scalar, source: Range<Int>)]) -> [(scalar: Unicode.Scalar, source: Range<Int>)] {
        var result: [(scalar: Unicode.Scalar, source: Range<Int>)] = []
        result.reserveCapacity(input.count)
        var index = 0
        while index < input.count {
            let (scalar, source) = input[index]
            index += 1
            switch scalar {
            case "\r":
                if index < input.count, input[index].scalar == "\n" {
                    result.append(("\n", source.lowerBound..<input[index].source.upperBound))
                    index += 1
                } else {
                    result.append(("\n", source))
                }
            case "\u{0C}": result.append(("\n", source))
            case "\0": result.append(("\u{FFFD}", source))
            default: result.append((scalar, source))
            }
        }
        return result
    }

    /// CSS's whitespace: space, tab and LF, which CR and FF are read as.
    static func isWhitespace(_ scalar: Unicode.Scalar) -> Bool { scalar == " " || scalar == "\t" || scalar == "\n" || scalar == "\r" || scalar == "\u{0C}" }

    /// `text` without CSS's whitespace at either end; nothing else is whitespace to CSS, not a
    /// no-break space or a vertical tab.
    static func trimmed(_ text: some StringProtocol) -> String {
        var scalars = text.unicodeScalars[...]
        while let first = scalars.first, isWhitespace(first) { scalars = scalars.dropFirst() }
        while let last = scalars.last, isWhitespace(last) { scalars = scalars.dropLast() }
        return String(String.UnicodeScalarView(scalars))
    }

    /// ASCII letters lower-cased and nothing else, as CSS matches names and keywords.
    static func asciiLowercased(_ text: some StringProtocol) -> String {
        var result = String.UnicodeScalarView()
        for scalar in text.unicodeScalars { result.append(("A"..."Z").contains(scalar) ? Unicode.Scalar(scalar.value + 32)! : scalar) }
        return String(result)
    }

    /// Whether two names or values are the same code points, as CSS and HTML compare them; Swift's
    /// `==` takes "é" and "e" with a combining acute, or ";" and U+037E, as one.
    static func same(_ first: some StringProtocol, _ second: some StringProtocol) -> Bool {
        first.utf8.elementsEqual(second.utf8)
    }

    // MARK: Declarations

    /// One declaration, as `CSS.Declaration`, with the bytes it was written as: from the end of the
    /// ";" before it to the start of the ";" after it.
    struct Part {
        let declaration: CSS.Declaration
        let source: Range<Int>
    }

    /// The declarations of a style attribute or of a rule's block, split at each ";" that ends one.
    /// A part with no ":" has an empty property.
    func declarations() -> [Part] {
        var parts: [Part] = []
        var start = 0
        var sourceStart = 0
        var depth = 0
        for (index, character) in characters.enumerated() where character.delimits {
            if "([{".unicodeScalars.contains(character.scalar) { depth += 1 }
            if ")]}".unicodeScalars.contains(character.scalar) { depth = max(0, depth - 1) }
            guard depth == 0, character.scalar == ";" else { continue }
            parts.append(Part(declaration: Self.declaration(characters[start..<index]), source: sourceStart..<character.source.lowerBound))
            start = index + 1
            sourceStart = character.source.upperBound
        }
        parts.append(Part(declaration: Self.declaration(characters[start...]), source: sourceStart..<bytes.count))
        return parts
    }

    private static func declaration(_ characters: ArraySlice<Character>) -> CSS.Declaration {
        var depth = 0
        var colon: Int?
        for index in characters.indices where characters[index].delimits {
            let scalar = characters[index].scalar
            if "([{".unicodeScalars.contains(scalar) { depth += 1 }
            if ")]}".unicodeScalars.contains(scalar) { depth = max(0, depth - 1) }
            if depth == 0, scalar == ":" {
                colon = index
                break
            }
        }
        guard let colon else { return CSS.Declaration(property: "", value: "", important: false) }
        let property = trimmed(characters[..<colon]).map { ("A"..."Z").contains($0.scalar) ? Unicode.Scalar($0.scalar.value + 32)! : $0.scalar }
        var value = trimmed(characters[(colon + 1)...])
        // "!important", with any space or comment after the "!", in any case.
        let word = Array("important".unicodeScalars)
        var important = false
        if value.count > word.count,
            zip(value.suffix(word.count), word).allSatisfy({ ("A"..."Z").contains($0.scalar) ? $0.scalar.value + 32 == $1.value : $0.scalar == $1 }) {
            let before = trimmed(value.dropLast(word.count))
            if let bang = before.last, bang.delimits, bang.scalar == "!" {
                important = true
                value = trimmed(before.dropLast())
            }
        }
        return CSS.Declaration(property: string(property), value: string(value.map(\.scalar)), important: important,
                               hasEscape: value.contains(where: \.isEscape))
    }

    private static func isSpace(_ scalar: Unicode.Scalar) -> Bool { isWhitespace(scalar) }

    private static func trimmed(_ characters: ArraySlice<Character>) -> ArraySlice<Character> {
        var slice = characters
        while let first = slice.first, isSpace(first.scalar) { slice = slice.dropFirst() }
        while let last = slice.last, isSpace(last.scalar) { slice = slice.dropLast() }
        return slice
    }

    private static func string(_ scalars: some Sequence<Unicode.Scalar>) -> String {
        var text = ""
        text.unicodeScalars.append(contentsOf: scalars)
        return text
    }

    // MARK: Rules

    /// Every style rule of a sheet: its selectors, and the bytes of its declaration block. Rules
    /// inside `@media`, `@supports` and the like count; `condition` gets each of those at-rules'
    /// preludes. `@font-face`, `@page` and other at-rules are passed over. The HTML comment marks
    /// Outlook wraps its sheets in are taken out of the selectors.
    func rules(_ rule: (_ selectors: String, _ block: Range<Int>) -> Void, condition: (String) -> Void) {
        var index = 0
        while index < characters.count {
            readRules(&index, { selectors, _, block in rule(selectors, block) }, condition)
        }
    }

    /// Every style rule of a sheet, found as `rules` finds them: its selectors as CSS read them,
    /// character by character, and the bytes of its declaration block.
    func selectorRules(_ rule: (_ selectors: ArraySlice<Character>, _ block: Range<Int>) -> Void) {
        var index = 0
        while index < characters.count {
            readRules(&index, { _, selectors, block in rule(characters[selectors], block) }, { _ in })
        }
    }

    /// The name of every at-rule of a sheet, in ASCII lower case, those inside `@media` and the
    /// like too.
    func atRuleNames() -> [String] {
        var names: [String] = []
        var index = 0
        while index < characters.count {
            readRules(&index, { _, _, _ in }, { _ in }, { names.append($0) })
        }
        return names
    }

    private static let grouping: Set<String> = ["media", "supports", "document", "-moz-document", "container", "layer", "scope"]

    /// Rules up to the end of the enclosing block, or of the sheet, leaving `index` after its "}".
    /// `atRule` hears each at-rule's name.
    private func readRules(_ index: inout Int, _ rule: (String, Range<Int>, Range<Int>) -> Void, _ condition: (String) -> Void,
                           _ atRule: (String) -> Void = { _ in }) {
        while index < characters.count {
            let start = index
            while index < characters.count, !(characters[index].delimits && "{;}".unicodeScalars.contains(characters[index].scalar)) {
                index += 1
            }
            var scalars = characters[start..<index].map(\.scalar)
            for mark in ["&lt;!--", "<!--", "-->"].map({ Array($0.unicodeScalars) }) { scalars = Self.removing(mark, from: scalars) }
            let prelude = Self.trimmed(Self.string(scalars))
            guard index < characters.count else { return }
            let delimiter = characters[index].scalar
            index += 1
            if delimiter == ";" { continue }
            if delimiter == "}" { return }
            if prelude.unicodeScalars.first == "@" {
                // The at-rule's name, as CSS reads a name: ASCII letters and digits, "-", "_" and
                // anything outside ASCII; matched in ASCII case.
                let name = Self.asciiLowercased(String(String.UnicodeScalarView(prelude.unicodeScalars.dropFirst().prefix { scalar in
                    !scalar.isASCII || ("a"..."z").contains(scalar) || ("A"..."Z").contains(scalar) || ("0"..."9").contains(scalar)
                        || scalar == "-" || scalar == "_"
                })))
                atRule(name)
                if Self.grouping.contains(where: { Self.same($0, name) }) {
                    condition(prelude)
                    readRules(&index, rule, condition, atRule)
                } else {
                    skipBlock(&index)
                }
            } else {
                let selectors = start..<(index - 1)
                let blockStart = characters[index - 1].source.upperBound
                let blockEnd = skipBlock(&index) ? characters[index - 1].source.lowerBound : bytes.count
                rule(prelude, selectors, blockStart..<max(blockStart, blockEnd))
            }
        }
    }

    /// `scalars` with every run of `mark` taken out.
    private static func removing(_ mark: [Unicode.Scalar], from scalars: [Unicode.Scalar]) -> [Unicode.Scalar] {
        var result: [Unicode.Scalar] = []
        var index = 0
        while index < scalars.count {
            if scalars[index...].starts(with: mark) {
                index += mark.count
            } else {
                result.append(scalars[index])
                index += 1
            }
        }
        return result
    }

    /// Moves `index` past the "}" that closes the block it is in: whether there was one.
    @discardableResult
    private func skipBlock(_ index: inout Int) -> Bool {
        var depth = 1
        while index < characters.count {
            let character = characters[index]
            index += 1
            guard character.delimits else { continue }
            if character.scalar == "{" { depth += 1 }
            if character.scalar == "}" { depth -= 1 }
            if depth == 0 { return true }
        }
        return false
    }

    // MARK: Tokenizing

    /// Reads comments, escapes, strings and URLs the way CSS Syntax 3 does.
    private struct Reader {
        let input: [(scalar: Unicode.Scalar, source: Range<Int>)]
        var output: [Character] = []
        var endsClean = true
        var escapesOutsideStrings = false
        private var index = 0

        init(_ input: [(scalar: Unicode.Scalar, source: Range<Int>)]) { self.input = input }

        mutating func read() {
            while index < input.count {
                let scalar = input[index].scalar
                if scalar == "/", next(1) == "*" {
                    let start = index
                    index += 2
                    while index < input.count, !(input[index].scalar == "*" && next(1) == "/") {
                        if input[index].scalar == "\\" { escapesOutsideStrings = true }
                        index += 1
                    }
                    if index >= input.count { endsClean = false }
                    index = min(index + 2, input.count)
                    emit(" ", delimits: true, from: start, comment: true)
                } else if scalar == "\\" {
                    if !startsWideHexEscape() { escapesOutsideStrings = true }
                    escape()
                } else if scalar == "\"" || scalar == "'" {
                    string(closedBy: scalar)
                } else if startsURL() {
                    url()
                } else {
                    emit(scalar, delimits: true, from: index)
                    index += 1
                }
            }
        }

        private func next(_ offset: Int) -> Unicode.Scalar? {
            index + offset < input.count ? input[index + offset].scalar : nil
        }

        private mutating func emit(_ scalar: Unicode.Scalar, delimits: Bool, from start: Int, comment: Bool = false, escape: Bool = false) {
            let end = max(index, start + 1)
            output.append(Character(scalar: scalar, delimits: delimits, source: input[start].source.lowerBound..<input[min(end, input.count) - 1].source.upperBound,
                                    isComment: comment, isEscape: escape))
        }

        private static func isNewline(_ scalar: Unicode.Scalar?) -> Bool { scalar == "\n" || scalar == "\r" || scalar == "\u{0C}" }
        /// An ASCII letter lower-cased; any other character as it is.
        private static func ascii(_ scalar: Unicode.Scalar) -> Unicode.Scalar {
            ("A"..."Z").contains(scalar) ? Unicode.Scalar(scalar.value + 32)! : scalar
        }
        private static func isHex(_ scalar: Unicode.Scalar?) -> Bool { scalar.map { $0.properties.isASCIIHexDigit } ?? false }
        /// A character a name or a number goes on with: an ASCII letter or digit, "-", "_", or
        /// anything outside ASCII.
        private static func isNameCharacter(_ scalar: Unicode.Scalar) -> Bool {
            ("a"..."z").contains(scalar) || ("A"..."Z").contains(scalar) || ("0"..."9").contains(scalar) || scalar == "-" || scalar == "_"
                || scalar.value >= 0x80
        }

        /// Whether the backslash at `index` starts a hex escape of a character outside ASCII: one
        /// to six hex digits standing for U+0080 to U+10FFFF, not a surrogate (DM5 fix round 5,
        /// ruling B2). It can't spell `url(`, a comment, a quote or a mark, and a name goes on with
        /// it as with the character it stands for; `escape` reads it as CSS does, the one
        /// whitespace after the digits with it. So the walk and WebKit read it alike.
        private func startsWideHexEscape() -> Bool {
            var value: UInt32 = 0
            var digits = 0
            while digits < 6, let digit = next(1 + digits), Self.isHex(digit) {
                value = value * 16 + (UInt32(String(digit), radix: 16) ?? 0)
                digits += 1
            }
            return digits > 0 && value >= 0x80 && value <= 0x10FFFF && !(0xD800...0xDFFF).contains(value)
        }

        /// An escape at `index`: the character it stands for, which never delimits. A backslash
        /// before a newline, or at the end, stands for itself.
        private mutating func escape() {
            let start = index
            guard let following = next(1), !Self.isNewline(following) else {
                if next(1) == nil { endsClean = false }
                emit("\\", delimits: false, from: start)
                index += 1
                return
            }
            index += 1
            var scalar = following
            if Self.isHex(following) {
                var digits = ""
                while digits.count < 6, Self.isHex(next(0)) {
                    digits.unicodeScalars.append(input[index].scalar)
                    index += 1
                }
                if next(0) == "\r", next(1) == "\n" { index += 2 } else if let space = next(0), [" ", "\t", "\n", "\r", "\u{0C}"].contains(space) { index += 1 }
                let value = UInt32(digits, radix: 16) ?? 0
                scalar = value == 0 || (0xD800...0xDFFF).contains(value) ? "\u{FFFD}" : Unicode.Scalar(value) ?? "\u{FFFD}"
            } else {
                index += 1
            }
            emit(scalar, delimits: false, from: start, escape: true)
        }

        /// A string up to its closing quote, or up to a newline, which ends it unclosed.
        private mutating func string(closedBy quote: Unicode.Scalar) {
            emit(quote, delimits: false, from: index)
            index += 1
            while index < input.count {
                let scalar = input[index].scalar
                if scalar == quote {
                    emit(scalar, delimits: false, from: index)
                    index += 1
                    return
                }
                if Self.isNewline(scalar) { return }
                if scalar == "\\" {
                    if Self.isNewline(next(1)) {
                        index += next(1) == "\r" && next(2) == "\n" ? 3 : 2
                    } else {
                        escape()
                    }
                    continue
                }
                emit(scalar, delimits: false, from: index)
                index += 1
            }
            endsClean = false
        }

        /// "url(" where a token starts, not followed by a quote: a URL token, which runs to ")".
        /// A token starts after a string, a URL, a comment or a mark, the "<!--" HTML's comment
        /// opens with among them; not after a name's character or an escape, which the name goes
        /// on with, nor after "#" or "@", which start one (probe, DM5 fix round 4).
        private func startsURL() -> Bool {
            guard index + 3 < input.count,
                zip(input[index..<(index + 4)].map(\.scalar), "url(".unicodeScalars).allSatisfy({ Self.ascii($0) == $1 })
            else { return false }
            if let previous = output.last {
                if previous.isEscape { return false }
                let scalar = previous.scalar
                if previous.delimits, scalar == "#" || scalar == "@" { return false }
                let opensComment = output.suffix(4).map(\.scalar) == ["<", "!", "-", "-"] && output.suffix(4).allSatisfy(\.delimits)
                if previous.delimits, Self.isNameCharacter(scalar), !opensComment { return false }
            }
            var after = index + 4
            while after < input.count, [" ", "\t", "\n", "\r", "\u{0C}"].contains(input[after].scalar) { after += 1 }
            return after >= input.count || !["\"", "'"].contains(input[after].scalar)
        }

        private mutating func url() {
            for _ in 0..<4 {
                emit(input[index].scalar, delimits: false, from: index)
                index += 1
            }
            while index < input.count {
                let scalar = input[index].scalar
                if scalar == ")" {
                    emit(scalar, delimits: false, from: index)
                    index += 1
                    return
                }
                if scalar == "\\" {
                    if !startsWideHexEscape() { escapesOutsideStrings = true }
                    escape()
                    continue
                }
                emit(scalar, delimits: false, from: index)
                index += 1
            }
            endsClean = false
        }
    }
}

/// Character references as a browser decodes them in an attribute value (HTML, section
/// 13.2.5.72): numeric ones with any number of digits, and the named ones that stand for ASCII,
/// which are the only ones that can change how CSS reads a value. Any other `&name;` is left as
/// written. That is right for a name the browser doesn't know, and wrong for one that stands for a
/// character outside ASCII, so darkening changes no value that holds one (`isPlain`).
nonisolated enum HTMLReferences {
    /// `text` decoded, its newlines read as HTML reads them first (`normalised`).
    static func decoded(_ text: String) -> String {
        guard text.utf8.contains(where: { $0 == UInt8(ascii: "&") || $0 == UInt8(ascii: "\r") }) else { return text }
        var result = ""
        result.unicodeScalars.append(contentsOf: decode(text).map(\.scalar))
        return result
    }

    /// Whether every "&" in `text` begins a reference this decoder reads exactly as the browser
    /// does: a numeric one, or `&quot;`, `&amp;`, `&apos;`, `&lt;` or `&gt;` (DM5 fix round 2).
    static func isPlain(_ text: String) -> Bool {
        let scalars = Array(text.unicodeScalars)
        for (index, scalar) in scalars.enumerated() where scalar == "&" {
            let rest = scalars[(index + 1)...]
            if rest.first == "#" {
                let afterHash = rest.dropFirst()
                if let mark = afterHash.first, mark == "x" || mark == "X" {
                    guard let digit = afterHash.dropFirst().first, digit.properties.isASCIIHexDigit else { return false }
                } else {
                    guard let digit = afterHash.first, ("0"..."9").contains(digit) else { return false }
                }
                continue
            }
            guard ["quot;", "amp;", "apos;", "lt;", "gt;"].contains(where: { rest.starts(with: $0.unicodeScalars) }) else { return false }
        }
        return true
    }

    /// Each character of `text`, with the bytes it was written as.
    static func scalars(_ text: String) -> [(scalar: Unicode.Scalar, source: Range<Int>)] {
        var result: [(scalar: Unicode.Scalar, source: Range<Int>)] = []
        var offset = 0
        for scalar in text.unicodeScalars {
            let width = UTF8.width(scalar)
            result.append((scalar, offset..<(offset + width)))
            offset += width
        }
        return result
    }

    /// Each character of `text` as HTML's input stream reads it (HTML, section 13.2.3.5), with the
    /// bytes it was written as: CR LF as one LF, and a lone CR as LF. The browser does this to the
    /// whole document before it decodes a reference, so a CR a reference stands for stays a CR
    /// (DM5 fix round 4, ruling C).
    static func normalised(_ text: String) -> [(scalar: Unicode.Scalar, source: Range<Int>)] {
        let input = scalars(text)
        guard text.utf8.contains(UInt8(ascii: "\r")) else { return input }
        var result: [(scalar: Unicode.Scalar, source: Range<Int>)] = []
        result.reserveCapacity(input.count)
        var index = 0
        while index < input.count {
            let (scalar, source) = input[index]
            index += 1
            guard scalar == "\r" else {
                result.append((scalar, source))
                continue
            }
            if index < input.count, input[index].scalar == "\n" {
                result.append(("\n", source.lowerBound..<input[index].source.upperBound))
                index += 1
            } else {
                result.append(("\n", source))
            }
        }
        return result
    }

    /// Each character of `text` with its references decoded, with the bytes it was written as;
    /// its newlines read as HTML reads them first (`normalised`).
    static func decode(_ text: String) -> [(scalar: Unicode.Scalar, source: Range<Int>)] {
        let input = normalised(text)
        guard text.utf8.contains(UInt8(ascii: "&")) else { return input }
        var result: [(scalar: Unicode.Scalar, source: Range<Int>)] = []
        var index = 0
        func isAlphanumeric(_ scalar: Unicode.Scalar) -> Bool {
            ("a"..."z").contains(scalar) || ("A"..."Z").contains(scalar) || ("0"..."9").contains(scalar)
        }
        while index < input.count {
            guard input[index].scalar == "&" else {
                result.append(input[index])
                index += 1
                continue
            }
            let start = index
            var end = index + 1
            if end < input.count, input[end].scalar == "#" {
                // &#123; or &#x7B;, any number of digits, leading zeros and all; the ";" optional.
                end += 1
                let hex = end < input.count && (input[end].scalar == "x" || input[end].scalar == "X")
                if hex { end += 1 }
                let digitsStart = end
                var value: UInt32 = 0
                while end < input.count, let digit = hex ? Self.hexValue(input[end].scalar) : Self.decimalValue(input[end].scalar) {
                    value = value > 0x10FFFF ? value : value * (hex ? 16 : 10) + digit
                    end += 1
                }
                guard end > digitsStart else {
                    result.append(input[index])
                    index += 1
                    continue
                }
                if end < input.count, input[end].scalar == ";" { end += 1 }
                result.append((Self.scalar(forReference: value), input[start].source.lowerBound..<input[end - 1].source.upperBound))
                index = end
                continue
            }
            while end < input.count, isAlphanumeric(input[end].scalar) { end += 1 }
            let name = String(String.UnicodeScalarView(input[(index + 1)..<end].map(\.scalar)))
            let source = { (end: Int) in input[start].source.lowerBound..<input[end - 1].source.upperBound }
            if !name.isEmpty, end < input.count, input[end].scalar == ";", let decoded = ascii[name] {
                for scalar in decoded.unicodeScalars { result.append((scalar, source(end + 1))) }
                index = end + 1
                continue
            }
            // A legacy name with no ";": decoded unless a letter, a digit or "=" follows.
            if let legacy = legacy.first(where: { name.hasPrefix($0.key) }) {
                let after = index + 1 + legacy.key.unicodeScalars.count
                if after >= input.count || !(isAlphanumeric(input[after].scalar) || input[after].scalar == "=") {
                    result.append((legacy.value, source(after)))
                    index = after
                    continue
                }
            }
            result.append(input[index])
            index += 1
        }
        return result
    }

    private static func decimalValue(_ scalar: Unicode.Scalar) -> UInt32? {
        ("0"..."9").contains(scalar) ? scalar.value - 48 : nil
    }

    private static func hexValue(_ scalar: Unicode.Scalar) -> UInt32? {
        switch scalar {
        case "0"..."9": scalar.value - 48
        case "a"..."f": scalar.value - 87
        case "A"..."F": scalar.value - 55
        default: nil
        }
    }

    /// The character a numeric reference stands for: U+FFFD for zero, a surrogate or a value past
    /// U+10FFFF; the Windows-1252 character for 0x80 to 0x9F where it has one; else the value.
    static func scalar(forReference value: UInt32) -> Unicode.Scalar {
        if value == 0 || value > 0x10FFFF || (0xD800...0xDFFF).contains(value) { return "\u{FFFD}" }
        if let replaced = windows1252[value], let scalar = Unicode.Scalar(replaced) { return scalar }
        return Unicode.Scalar(value) ?? "\u{FFFD}"
    }

    /// HTML's table for numeric references from 0x80 to 0x9F.
    private static let windows1252: [UInt32: UInt32] = [
        0x80: 0x20AC, 0x82: 0x201A, 0x83: 0x0192, 0x84: 0x201E, 0x85: 0x2026, 0x86: 0x2020, 0x87: 0x2021, 0x88: 0x02C6,
        0x89: 0x2030, 0x8A: 0x0160, 0x8B: 0x2039, 0x8C: 0x0152, 0x8E: 0x017D, 0x91: 0x2018, 0x92: 0x2019, 0x93: 0x201C,
        0x94: 0x201D, 0x95: 0x2022, 0x96: 0x2013, 0x97: 0x2014, 0x98: 0x02DC, 0x99: 0x2122, 0x9A: 0x0161, 0x9B: 0x203A,
        0x9C: 0x0153, 0x9E: 0x017E, 0x9F: 0x0178,
    ]

    /// Every named reference that stands for ASCII (HTML, section 13.5).
    private static let ascii: [String: String] = [
        "Tab": "\t", "NewLine": "\n", "excl": "!", "quot": "\"", "QUOT": "\"", "num": "#", "dollar": "$", "percnt": "%",
        "amp": "&", "AMP": "&", "apos": "'", "lpar": "(", "rpar": ")", "ast": "*", "midast": "*", "plus": "+", "comma": ",",
        "period": ".", "sol": "/", "colon": ":", "semi": ";", "lt": "<", "LT": "<", "equals": "=", "gt": ">", "GT": ">",
        "quest": "?", "commat": "@", "lsqb": "[", "lbrack": "[", "bsol": "\\", "rsqb": "]", "rbrack": "]", "Hat": "^",
        "lowbar": "_", "UnderBar": "_", "grave": "`", "DiacriticalGrave": "`", "lcub": "{", "lbrace": "{", "verbar": "|",
        "vert": "|", "VerticalLine": "|", "rcub": "}", "rbrace": "}", "fjlig": "fj",
    ]

    /// The names a browser still decodes without a ";" that stand for ASCII.
    private static let legacy: [String: Unicode.Scalar] = [
        "amp": "&", "AMP": "&", "lt": "<", "LT": "<", "gt": ">", "GT": ">", "quot": "\"", "QUOT": "\"",
    ]
}
