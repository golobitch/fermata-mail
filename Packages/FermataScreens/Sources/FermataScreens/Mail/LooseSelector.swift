import Foundation

/// A sender's selector, read loosely to tell whether it may pick an element (DM5 fix round 1, I1).
/// It errs one way only: where a browser may match, it says yes.
///
/// - A compound's type, classes and ids must match, read as CSS reads them (an escape is the
///   character it stands for, a comment is nothing) and matched as a document with no doctype
///   matches them, in any ASCII case.
/// - Attribute tests and pseudo-classes count as met, so `a:hover` may pick every link.
/// - `>` reads as loosely as a space. A compound before `+`, `~` or `||` names a sibling, whose
///   ancestors are the element's own, so it is passed over.
/// - A compound naming an element the HTML parser adds where none is written (`html`, `head`,
///   `body`, `tbody`, `tr`, `colgroup`) counts as met, as does one CSS couldn't read.
/// - A selector with a pseudo-element picks no text of the page, except `::first-line` and
///   `::first-letter`, which pick part of their element's.
nonisolated struct LooseSelector {
    /// An element as a selector sees it.
    struct Element {
        let name: String
        let classes: [String]
        let id: String?

        /// `classes` and `id` are the attributes' values, decoded.
        init(name: String, classes: String?, id: String?) {
            self.name = LooseSelector.lowercased(name)
            // Split at HTML's whitespace by code point: CR LF is whitespace twice over, and a space
            // with a combining mark after it is still a space (DM5 fix round 3).
            self.classes = (classes ?? "").unicodeScalars.split(whereSeparator: LooseSelector.isSpace).map {
                LooseSelector.lowercased(String(String.UnicodeScalarView($0)))
            }
            self.id = id.map(LooseSelector.lowercased)
        }
    }

    private struct Compound {
        var type: String?
        var classes: [String] = []
        var ids: [String] = []
        /// Holds something CSS can't read as a selector, so it may be any element.
        var anything = false

        /// Names compared by code point, as the browser compares them, not by Swift's canonical
        /// equivalence.
        func matches(_ element: Element) -> Bool {
            anything || ((type.map { CSSText.same($0, element.name) } ?? true)
                && classes.allSatisfy { name in element.classes.contains { CSSText.same($0, name) } }
                && ids.allSatisfy { id in element.id.map { CSSText.same($0, id) } ?? false })
        }
    }

    /// The compound the element must match.
    private let subject: Compound
    /// The compounds its ancestors must match, the nearest first.
    private let ancestors: [Compound]

    /// Each selector of a rule's list, as `CSSText` read it. One that picks no text of the page
    /// is left out.
    static func list(_ characters: some Collection<CSSText.Character>) -> [LooseSelector] {
        var selectors: [LooseSelector] = []
        var current: [CSSText.Character] = []
        var depth = 0
        for character in characters where !character.isComment {
            if character.delimits {
                if "([".unicodeScalars.contains(character.scalar) { depth += 1 }
                if ")]".unicodeScalars.contains(character.scalar) { depth = max(0, depth - 1) }
                if depth == 0, character.scalar == "," {
                    selectors += LooseSelector(current).map { [$0] } ?? []
                    current = []
                    continue
                }
            }
            current.append(character)
        }
        return selectors + (LooseSelector(current).map { [$0] } ?? [])
    }

    /// Whether the selector may pick `element`, inside `open` (the outermost first).
    func mayPick(_ element: Element, inside open: [Element]) -> Bool {
        guard subject.matches(element) else { return false }
        var remaining = open[...]
        for compound in ancestors where !Self.implied.contains(compound.type ?? "") {
            guard let index = remaining.lastIndex(where: compound.matches) else { return false }
            remaining = remaining[..<index]
        }
        return true
    }

    /// Elements the HTML parser adds where none is written.
    private static let implied: Set<String> = ["html", "head", "body", "tbody", "tr", "colgroup"]

    /// One complex selector; nil if it picks no text of the page.
    private init?(_ characters: [CSSText.Character]) {
        var characters = characters[...]
        // The comment marks a sheet may open with, as the parser drops them.
        while let first = characters.first {
            if first.delimits, Self.isSpace(first.scalar) {
                characters = characters.dropFirst()
            } else if Self.starts(characters, with: "<!--") {
                characters = characters.dropFirst(4)
            } else if Self.starts(characters, with: "-->") {
                characters = characters.dropFirst(3)
            } else {
                break
            }
        }

        // Compounds, and for each after the first whether a sibling combinator comes before it.
        var compounds: [[CSSText.Character]] = [[]]
        var siblingBefore: [Bool] = []
        var breaks = false
        var sibling = false
        var depth = 0
        var index = characters.startIndex
        while index < characters.endIndex {
            let character = characters[index]
            index += 1
            if character.delimits, depth == 0 {
                if Self.isSpace(character.scalar) {
                    breaks = true
                    continue
                }
                if ">+~".unicodeScalars.contains(character.scalar) {
                    breaks = true
                    sibling = sibling || character.scalar != ">"
                    continue
                }
                if character.scalar == "|", index < characters.endIndex, characters[index].delimits, characters[index].scalar == "|" {
                    index += 1
                    breaks = true
                    sibling = true
                    continue
                }
            }
            if breaks, !compounds[compounds.count - 1].isEmpty {
                compounds.append([])
                siblingBefore.append(sibling)
            }
            breaks = false
            sibling = false
            if character.delimits {
                if "([".unicodeScalars.contains(character.scalar) { depth += 1 }
                if ")]".unicodeScalars.contains(character.scalar) { depth = max(0, depth - 1) }
            }
            compounds[compounds.count - 1].append(character)
        }

        var read: [Compound] = []
        for compound in compounds {
            guard let parsed = Self.compound(compound) else { return nil }
            read.append(parsed)
        }
        subject = read.removeLast()
        var ancestors: [Compound] = []
        for (offset, compound) in read.enumerated().reversed() where !siblingBefore[offset] {
            ancestors.append(compound)
        }
        self.ancestors = ancestors
    }

    /// A compound selector read; nil if it names a pseudo-element that holds no text of the page.
    private static func compound(_ characters: [CSSText.Character]) -> Compound? {
        var compound = Compound()
        var index = 0
        func at(_ scalar: Unicode.Scalar) -> Bool {
            index < characters.count && characters[index].delimits && characters[index].scalar == scalar
        }
        func name() -> String {
            var text = ""
            while index < characters.count, isNameCharacter(characters[index]) {
                text.unicodeScalars.append(characters[index].scalar)
                index += 1
            }
            return lowercased(text)
        }
        // Past the bracket at `index` and what it holds.
        func skipGroup() {
            var depth = 0
            while index < characters.count {
                let character = characters[index]
                index += 1
                guard character.delimits else { continue }
                if "([".unicodeScalars.contains(character.scalar) { depth += 1 }
                if ")]".unicodeScalars.contains(character.scalar) { depth -= 1 }
                if depth == 0 { return }
            }
        }

        // The type, with or without a namespace before "|".
        if at("*") || (index < characters.count && isNameCharacter(characters[index])) || at("|") {
            var type = at("*") ? "*" : name()
            if type == "*" { index += 1 }
            if at("|") {
                index += 1
                type = at("*") ? "*" : name()
                if type == "*" { index += 1 }
            }
            compound.type = type == "*" ? nil : type
            if type.isEmpty { compound.anything = true }
        }
        while index < characters.count {
            if at(".") || at("#") {
                let isClass = at(".")
                index += 1
                let value = name()
                if value.isEmpty {
                    compound.anything = true
                } else if isClass {
                    compound.classes.append(value)
                } else {
                    compound.ids.append(value)
                }
            } else if at("[") {
                skipGroup()
            } else if at(":") {
                index += 1
                let isElement = at(":")
                if isElement { index += 1 }
                let pseudo = name()
                if at("(") { skipGroup() }
                if isElement || ["before", "after", "first-line", "first-letter"].contains(pseudo) {
                    guard ["first-line", "first-letter"].contains(pseudo) else { return nil }
                }
            } else {
                compound.anything = true
                index += 1
            }
        }
        return compound
    }

    /// A character of a CSS name: an escape, or an ASCII letter, digit, "-" or "_", or any
    /// character outside ASCII.
    private static func isNameCharacter(_ character: CSSText.Character) -> Bool {
        if character.isEscape { return true }
        guard character.delimits else { return false }
        let scalar = character.scalar
        return scalar.isASCII ? (("a"..."z").contains(scalar) || ("A"..."Z").contains(scalar) || ("0"..."9").contains(scalar) || scalar == "-"
            || scalar == "_") : true
    }

    fileprivate static func isSpace(_ scalar: Unicode.Scalar) -> Bool { " \t\n\r\u{0C}".unicodeScalars.contains(scalar) }

    private static func starts(_ characters: ArraySlice<CSSText.Character>, with text: String) -> Bool {
        let scalars = Array(text.unicodeScalars)
        guard characters.count >= scalars.count else { return false }
        return zip(characters.prefix(scalars.count), scalars).allSatisfy { $0.delimits && $0.scalar == $1 }
    }

    /// ASCII letters lower-cased, and nothing else, as HTML compares names.
    static func lowercased(_ text: String) -> String {
        var result = ""
        result.unicodeScalars.append(contentsOf: text.unicodeScalars.map { ("A"..."Z").contains($0) ? Unicode.Scalar($0.value + 32)! : $0 })
        return result
    }
}
