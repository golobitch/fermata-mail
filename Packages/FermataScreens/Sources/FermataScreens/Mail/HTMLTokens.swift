import Foundation

/// A document's tokens as a browser's tokenizer emits them (HTML, section 13.2.5), state by state,
/// for darkening to check what it wrote against what it was given (DM5 fix round 2). It is written
/// apart from `SanitisedHTML`'s walk and shares none of its code, so a mistake in one is caught by
/// the other. Character references are left as written and text is kept whole, so two documents
/// read the same only if the browser reads them the same. Tokens are compared by code point, as
/// HTML compares names, not by Swift's canonical equivalence, which takes "é" and "e" with a
/// combining acute, or ";" and U+037E, as one (DM5 fix round 3).
nonisolated enum HTMLTokens {
    enum Token: Equatable {
        case doctype(String)
        case startTag(name: String, attributes: [Attribute])
        case endTag(name: String)
        case comment(String)
        case text(String)
        /// The text of a `style` element.
        case styleText(String)

        static func == (first: Token, second: Token) -> Bool {
            switch (first, second) {
            case (.doctype(let a), .doctype(let b)), (.endTag(let a), .endTag(let b)), (.comment(let a), .comment(let b)),
                 (.text(let a), .text(let b)), (.styleText(let a), .styleText(let b)):
                return same(a, b)
            case (.startTag(let a, let first), .startTag(let b, let second)):
                return same(a, b) && first == second
            default:
                return false
            }
        }
    }

    struct Attribute: Equatable {
        let name: String
        var value: String

        static func == (first: Attribute, second: Attribute) -> Bool {
            same(first.name, second.name) && same(first.value, second.value)
        }
    }

    /// The same code points. The walk has a helper of its own; this one is written apart.
    private static func same(_ first: String, _ second: String) -> Bool {
        first.unicodeScalars.elementsEqual(second.unicodeScalars)
    }

    /// The tokens of `html`, or nil if it holds an element after which how the browser reads the
    /// rest depends on more than the tokenizer: script data, scripting, `plaintext`, a `select` or
    /// `frameset`'s tree builder, or foreign content's CDATA.
    static func read(_ html: String) -> [Token]? {
        var tokenizer = Tokenizer(html)
        return tokenizer.run()
    }

    /// Whether `rewritten` is `html` as the browser reads it but for colours: the same tokens, in
    /// the same order, with the same names, attributes, values, text and comments, apart from the
    /// `style` and `bgcolor` attributes, `font`'s `color` and `body`'s `text`, and the text of
    /// style sheets. False if either can't be read.
    static func keepsMarkup(_ html: String, _ rewritten: String) -> Bool {
        guard let before = read(html), let after = read(rewritten) else { return false }
        return before.map(withoutColours) == after.map(withoutColours)
    }

    private static func withoutColours(_ token: Token) -> Token {
        switch token {
        case .startTag(let name, let attributes):
            .startTag(name: name, attributes: attributes.filter { attribute in
                !(["style", "bgcolor"].contains(attribute.name) || (name == "font" && attribute.name == "color")
                    || (name == "body" && attribute.name == "text"))
            })
        case .styleText: .styleText("")
        default: token
        }
    }

    /// Elements whose content the tree builder has the tokenizer read as text, up to their own
    /// end tag.
    private static let rawText: Set<String> = ["style", "xmp", "title", "textarea"]
    /// Elements after which the tokenizer alone doesn't say how the rest is read.
    private static let unsupported: Set<String> = [
        "script", "iframe", "noembed", "noframes", "noscript", "plaintext", "select", "frameset", "svg", "math",
    ]

    private struct Tokenizer {
        enum State {
            case data, rawText, tagOpen, endTagOpen, tagName, beforeAttributeName, attributeName, afterAttributeName
            case beforeAttributeValue, attributeValueDoubleQuoted, attributeValueSingleQuoted, attributeValueUnquoted
            case afterAttributeValueQuoted, selfClosingStartTag, bogusComment, markupDeclarationOpen
            case commentStart, commentStartDash, comment, commentEndDash, commentEnd, commentEndBang, doctype
        }

        private let input: [Unicode.Scalar]
        private var position = 0
        private var state = State.data
        private var tokens: [Token] = []
        private var text = ""
        private var tagIsEnd = false
        private var tagName = ""
        private var attributes: [Attribute] = []
        private var attributeName = ""
        /// Where the attribute being read is in `attributes`; nil while its name is read, and for
        /// one whose name the tag has already, which the browser drops.
        private var current: Int?
        private var data = ""
        /// The element whose text is being read, in `rawText`.
        private var rawTextName = ""
        private var unreadable = false

        init(_ html: String) {
            // CR LF and CR alone are read as LF.
            var scalars: [Unicode.Scalar] = []
            scalars.reserveCapacity(html.unicodeScalars.count)
            var afterCR = false
            for scalar in html.unicodeScalars {
                if scalar == "\n", afterCR {
                    afterCR = false
                    continue
                }
                afterCR = scalar == "\r"
                scalars.append(afterCR ? "\n" : scalar)
            }
            input = scalars
        }

        mutating func run() -> [Token]? {
            while !unreadable {
                let next: Unicode.Scalar? = position < input.count ? input[position] : nil
                position += 1
                switch state {
                case .data:
                    switch next {
                    case "<": state = .tagOpen
                    case nil: return finish()
                    case let character?: text.unicodeScalars.append(character)
                    }
                case .rawText:
                    switch next {
                    case nil: return finish()
                    case "<" where isAppropriateEndTag(at: position):
                        // The tag name state reads what ends the name.
                        beginTag(end: true)
                        tagName = rawTextName
                        position += 1 + rawTextName.unicodeScalars.count
                        state = .tagName
                    case let character?: text.unicodeScalars.append(character)
                    }
                case .tagOpen:
                    switch next {
                    case "!": state = .markupDeclarationOpen
                    case "/": state = .endTagOpen
                    case let character? where isASCIILetter(character):
                        beginTag(end: false)
                        reconsume(in: .tagName)
                    case "?":
                        data = ""
                        reconsume(in: .bogusComment)
                    case nil:
                        text += "<"
                        return finish()
                    default:
                        text += "<"
                        reconsume(in: .data)
                    }
                case .endTagOpen:
                    switch next {
                    case let character? where isASCIILetter(character):
                        beginTag(end: true)
                        reconsume(in: .tagName)
                    case ">": state = .data
                    case nil:
                        text += "</"
                        return finish()
                    default:
                        data = ""
                        reconsume(in: .bogusComment)
                    }
                case .tagName:
                    switch next {
                    case let character? where isWhitespace(character): state = .beforeAttributeName
                    case "/": state = .selfClosingStartTag
                    case ">": emitTag()
                    case nil: return finish()
                    case let character?: tagName.unicodeScalars.append(lowercased(character))
                    }
                case .beforeAttributeName:
                    switch next {
                    case let character? where isWhitespace(character): break
                    case "/", ">", nil: reconsume(in: .afterAttributeName)
                    case "=":
                        attributeName = "="
                        state = .attributeName
                    default:
                        attributeName = ""
                        reconsume(in: .attributeName)
                    }
                case .attributeName:
                    switch next {
                    case let character? where isWhitespace(character):
                        endAttributeName()
                        reconsume(in: .afterAttributeName)
                    case "/", ">", nil:
                        endAttributeName()
                        reconsume(in: .afterAttributeName)
                    case "=":
                        endAttributeName()
                        state = .beforeAttributeValue
                    case let character?: attributeName.unicodeScalars.append(lowercased(character))
                    }
                case .afterAttributeName:
                    switch next {
                    case let character? where isWhitespace(character): break
                    case "/": state = .selfClosingStartTag
                    case "=": state = .beforeAttributeValue
                    case ">": emitTag()
                    case nil: return finish()
                    default:
                        attributeName = ""
                        reconsume(in: .attributeName)
                    }
                case .beforeAttributeValue:
                    switch next {
                    case let character? where isWhitespace(character): break
                    case "\"": state = .attributeValueDoubleQuoted
                    case "'": state = .attributeValueSingleQuoted
                    case ">": emitTag()
                    default: reconsume(in: .attributeValueUnquoted)
                    }
                case .attributeValueDoubleQuoted, .attributeValueSingleQuoted:
                    let quote: Unicode.Scalar = state == .attributeValueDoubleQuoted ? "\"" : "'"
                    switch next {
                    case quote?: state = .afterAttributeValueQuoted
                    case nil: return finish()
                    case let character?: appendValue(character)
                    }
                case .attributeValueUnquoted:
                    switch next {
                    case let character? where isWhitespace(character): state = .beforeAttributeName
                    case ">": emitTag()
                    case nil: return finish()
                    case let character?: appendValue(character)
                    }
                case .afterAttributeValueQuoted:
                    switch next {
                    case let character? where isWhitespace(character): state = .beforeAttributeName
                    case "/": state = .selfClosingStartTag
                    case ">": emitTag()
                    case nil: return finish()
                    default: reconsume(in: .beforeAttributeName)
                    }
                case .selfClosingStartTag:
                    switch next {
                    case ">": emitTag()
                    case nil: return finish()
                    default: reconsume(in: .beforeAttributeName)
                    }
                case .bogusComment:
                    switch next {
                    case ">": emitComment()
                    case nil:
                        emitComment()
                        return finish()
                    case let character?: data.unicodeScalars.append(character)
                    }
                case .markupDeclarationOpen:
                    position -= 1
                    data = ""
                    if starts(with: "--", caseInsensitive: false) {
                        position += 2
                        state = .commentStart
                    } else if starts(with: "doctype", caseInsensitive: true) {
                        position += 7
                        state = .doctype
                    } else {
                        // `<![CDATA[` outside foreign content, and anything else.
                        state = .bogusComment
                    }
                case .commentStart:
                    switch next {
                    case "-": state = .commentStartDash
                    case ">": emitComment()
                    default: reconsume(in: .comment)
                    }
                case .commentStartDash:
                    switch next {
                    case "-": state = .commentEnd
                    case ">": emitComment()
                    case nil:
                        emitComment()
                        return finish()
                    default:
                        data += "-"
                        reconsume(in: .comment)
                    }
                case .comment:
                    switch next {
                    case "-": state = .commentEndDash
                    case nil:
                        emitComment()
                        return finish()
                    case let character?: data.unicodeScalars.append(character)
                    }
                case .commentEndDash:
                    switch next {
                    case "-": state = .commentEnd
                    case nil:
                        emitComment()
                        return finish()
                    default:
                        data += "-"
                        reconsume(in: .comment)
                    }
                case .commentEnd:
                    switch next {
                    case ">": emitComment()
                    case "!": state = .commentEndBang
                    case "-": data += "-"
                    case nil:
                        emitComment()
                        return finish()
                    default:
                        data += "--"
                        reconsume(in: .comment)
                    }
                case .commentEndBang:
                    switch next {
                    case "-":
                        data += "--!"
                        state = .commentEndDash
                    case ">": emitComment()
                    case nil:
                        emitComment()
                        return finish()
                    default:
                        data += "--!"
                        reconsume(in: .comment)
                    }
                case .doctype:
                    // Every DOCTYPE state ends the token at ">", quoted identifiers included.
                    switch next {
                    case ">":
                        tokens.append(.doctype(data))
                        state = .data
                    case nil:
                        tokens.append(.doctype(data))
                        return finish()
                    case let character?: data.unicodeScalars.append(character)
                    }
                }
            }
            return nil
        }

        private mutating func reconsume(in state: State) {
            position -= 1
            self.state = state
        }

        /// A tag begins: the text before it is done. Nothing is emitted until its ">", so a tag the
        /// document ends inside is dropped, as the browser drops it.
        private mutating func beginTag(end: Bool) {
            emitText()
            tagIsEnd = end
            tagName = ""
            attributes = []
            current = nil
        }

        /// The name is read: a new attribute, unless the tag has one of that name already, the same
        /// code points.
        private mutating func endAttributeName() {
            if attributes.contains(where: { $0.name.unicodeScalars.elementsEqual(attributeName.unicodeScalars) }) {
                current = nil
            } else {
                attributes.append(Attribute(name: attributeName, value: ""))
                current = attributes.count - 1
            }
        }

        private mutating func appendValue(_ character: Unicode.Scalar) {
            guard let current else { return }
            attributes[current].value.unicodeScalars.append(character)
        }

        /// The tag read, emitted. After a start tag the tree builder may have the tokenizer read
        /// text, or the tokenizer can no longer say how the rest is read.
        private mutating func emitTag() {
            state = .data
            if tagIsEnd {
                tokens.append(.endTag(name: tagName))
                return
            }
            tokens.append(.startTag(name: tagName, attributes: attributes))
            if unsupported.contains(tagName) {
                unreadable = true
            } else if rawText.contains(tagName) {
                rawTextName = tagName
                state = .rawText
            }
        }

        private mutating func emitComment() {
            tokens.append(.comment(data))
            data = ""
            state = .data
        }

        private mutating func emitText() {
            guard !text.isEmpty else { return }
            tokens.append(state == .rawText && rawTextName == "style" ? .styleText(text) : .text(text))
            text = ""
        }

        private mutating func finish() -> [Token] {
            emitText()
            return tokens
        }

        /// Whether "</", the name of the element whose text is read in any case, and whitespace,
        /// "/" or ">" start at `start`, just after a "<": that element's end tag.
        private func isAppropriateEndTag(at start: Int) -> Bool {
            guard start < input.count, input[start] == "/" else { return false }
            let name = Array(rawTextName.unicodeScalars)
            let end = start + 1 + name.count
            guard end < input.count, isWhitespace(input[end]) || input[end] == "/" || input[end] == ">" else { return false }
            return name.indices.allSatisfy { lowercased(input[start + 1 + $0]) == name[$0] }
        }

        private func starts(with word: String, caseInsensitive: Bool) -> Bool {
            let scalars = Array(word.unicodeScalars)
            guard position + scalars.count <= input.count else { return false }
            return scalars.indices.allSatisfy { offset in
                let character = input[position + offset]
                return (caseInsensitive ? lowercased(character) : character) == scalars[offset]
            }
        }

        private func isASCIILetter(_ scalar: Unicode.Scalar) -> Bool {
            ("a"..."z").contains(scalar) || ("A"..."Z").contains(scalar)
        }

        private func isWhitespace(_ scalar: Unicode.Scalar) -> Bool {
            scalar == " " || scalar == "\t" || scalar == "\n" || scalar == "\u{0C}"
        }

        private func lowercased(_ scalar: Unicode.Scalar) -> Unicode.Scalar {
            ("A"..."Z").contains(scalar) ? Unicode.Scalar(scalar.value + 32)! : scalar
        }
    }
}
