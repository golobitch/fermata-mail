import Foundation

/// Which elements are open as HTML's tree builder reads an email's tags (HTML, section 13.2.6, "in
/// body" and the table modes), as far as darkening follows it. Darkening decides each element's
/// colours from the elements it sits in, so it must see them as WebKit builds them: a `div` closes
/// an open paragraph, a cell closes the cell before it, an end tag closes nothing past a cell or a
/// table, nor past a block when it names an inline, and `</body>` closes nothing at all (the final
/// review's stray end tag, RF-DM-4).
///
/// It reads the open elements by name in a document in quirks mode, whose head is open before the
/// email starts: Fermata's page has no doctype, and an email's own comes too late to count. Where
/// HTML would move an element, open one again, rebuild part of the tree or drop a tag the walk
/// would have to pass over, there is no answer, and the email is shown in its own colours:
/// - a formatting element (`b`, `font`, `a` and the like) closed by anything but its own end tag,
///   which HTML opens again round what follows; an end tag of one with a block inside it, which
///   HTML's adoption agency moves; an `a` or `nobr` opened where one is open with a block or
///   another formatting element inside it;
/// - an element written in a table but outside its cells, which HTML moves out in front of the
///   table; a table part outside a table, which HTML drops; a table part in a caption, or a table
///   opened where a row goes, which closes the table that is open;
/// - `html` or `body` with attributes once the body has started, which HTML adds to the elements
///   already open; and the tags in `notFollowed`.
nonisolated enum HTMLTreeShape {
    /// What a start tag does to the open elements.
    struct Insertion: Equatable {
        /// How many of the open elements stay open: the rest close before the element opens.
        var kept: Int
        /// The elements HTML opens first where none is written, outermost first: a table body, a
        /// row, a column group.
        var implied: [String] = []
        /// Whether the tag opens an element of its own; not where HTML passes over it or adds its
        /// attributes to an element already open.
        var opens = true
    }

    /// What the start tag `name` does to `open`, the open elements by name, outermost first, as
    /// HTML holds them. `bodyStarted` says whether a tag has opened the body yet.
    static func insertion(of name: String, hasAttributes: Bool, bodyStarted: Bool, open: [String]) -> Insertion? {
        var stack = Stack(names: open)
        // A name with a letter outside ASCII is no element HTML treats apart.
        let ascii = isASCII(name)
        if ascii {
            switch name {
            case "html", "body":
                // Fermata's page opens `html` before the email starts, so the email's adds its
                // attributes to it; so does a `body` once the body has started. Before anything
                // opens in the body, that comes to the same as an element round all that follows.
                let first = name == "html" ? open.isEmpty : open.allSatisfy { $0 == "html" }
                if first, !bodyStarted { return Insertion(kept: open.count) }
                return hasAttributes ? nil : Insertion(kept: open.count, opens: false)
            case "head":
                // The head is open before the email starts; another is passed over.
                return Insertion(kept: open.count, opens: false)
            case _ where notFollowed.contains(name):
                return nil
            default:
                break
            }
        }
        // In a column group, any tag but a column closes the group.
        if stack.current == "colgroup", !(ascii && (name == "col" || name == "template")) { stack.names.removeLast() }
        if ascii, tableParts.contains(name) { return stack.insertingTablePart(name) }
        if let current = stack.current, tableContexts.contains(current) {
            // In a table, a section or a row, outside a cell, HTML moves what is written out in
            // front of the table, but for a style sheet and an element with no content; and a
            // table there closes the one that is open.
            guard ascii, ["style", "script", "template"].contains(name) || void.contains(name) else { return nil }
            return Insertion(kept: stack.names.count)
        }
        guard ascii else { return Insertion(kept: stack.names.count) }
        switch name {
        case "li":
            guard stack.closeListItem(named: ["li"]), stack.closeParagraph() else { return nil }
        case "dd", "dt":
            guard stack.closeListItem(named: ["dd", "dt"]), stack.closeParagraph() else { return nil }
        case _ where headings.contains(name):
            guard stack.closeParagraph() else { return nil }
            if let current = stack.current, headings.contains(current) { stack.names.removeLast() }
        case "a":
            // An `a` still open since the last marker closes first, by the adoption agency.
            guard let index = stack.innermost("a", sinceMarker: true) else { break }
            guard case .closes(index)? = stack.adoptionAgency("a"), stack.close(from: index, endTagNamesIt: true) else { return nil }
        case "nobr":
            guard stack.index(of: ["nobr"], scope: defaultScope) != nil else { break }
            guard case .closes(let from)? = stack.adoptionAgency("nobr"), stack.close(from: from, endTagNamesIt: true) else { return nil }
        case "rb", "rtc":
            if stack.index(of: ["ruby"], scope: defaultScope) != nil { stack.generateImpliedEndTags(except: []) }
        case "rp", "rt":
            if stack.index(of: ["ruby"], scope: defaultScope) != nil { stack.generateImpliedEndTags(except: ["rtc"]) }
        default:
            // In quirks mode a table leaves an open paragraph open.
            if closesParagraph.contains(name) { guard stack.closeParagraph() else { return nil } }
        }
        return Insertion(kept: stack.names.count)
    }

    /// How many of `open` stay open after the end tag `name`, as HTML closes elements.
    static func kept(afterEndTag name: String, open: [String]) -> Int? {
        var stack = Stack(names: open)
        let ascii = isASCII(name)
        // In a column group, any end tag but the group's own closes the group first.
        if stack.current == "colgroup", !(ascii && ["colgroup", "col", "template"].contains(name)) { stack.names.removeLast() }
        guard ascii else { return stack.anyOtherEndTag(name) }
        let index: Int?
        switch name {
        case "html", "body", "head", "br", "col":
            // `</body>` and `</html>` close nothing, so what follows is still in the body; a
            // stray `</head>` is passed over, and `</br>` is a line break.
            return stack.names.count
        case "colgroup":
            index = stack.current == "colgroup" ? stack.names.count - 1 : nil
        case "template":
            index = stack.names.lastIndex(of: "template")
        case _ where tableEndTags.contains(name):
            index = stack.index(of: [name], scope: tableScope)
        case "p":
            index = stack.index(of: ["p"], scope: buttonScope)
        case "li":
            index = stack.index(of: ["li"], scope: listItemScope)
        case _ where headings.contains(name):
            index = stack.index(of: headings, scope: defaultScope)
        case _ where formatting.contains(name):
            switch stack.adoptionAgency(name) {
            case .closes(let from)?: return stack.close(from: from, endTagNamesIt: true) ? stack.names.count : nil
            case .passedOver?: return stack.names.count
            case nil: return nil
            }
        case _ where scopedEndTags.contains(name):
            index = stack.index(of: [name], scope: defaultScope)
        default:
            return stack.anyOtherEndTag(name)
        }
        guard let index else { return stack.names.count }
        return stack.close(from: index) ? stack.names.count : nil
    }

    /// Each element with an `id`, by its id, with the elements it sits in, outermost first, as
    /// this reads HTML's tree; nil where it doesn't follow it. The tests hold it to WebKit's.
    static func ancestors(ofElementsWithIDsIn html: String) -> [String: [String]]? {
        var stack: [String] = []
        var bodyStarted = false
        var failed = false
        var ancestors: [String: [String]] = [:]
        let followed = SanitisedHTML.rewrite(html, tag: { tag, _ in
            guard !failed, let insertion = insertion(of: tag.name, hasAttributes: !tag.attributes.isEmpty,
                                                     bodyStarted: bodyStarted, open: stack) else {
                failed = true
                return nil
            }
            if startsBody(tag.name) { bodyStarted = true }
            stack.removeSubrange(insertion.kept...)
            stack += insertion.implied
            guard insertion.opens else { return nil }
            if let id = tag["id"] { ancestors[id] = stack }
            if !void.contains(tag.name) { stack.append(tag.name) }
            return nil
        }, endTag: { name in
            guard !failed, let kept = kept(afterEndTag: name, open: stack) else {
                failed = true
                return
            }
            stack.removeSubrange(kept...)
        }, styleSheet: { _ in nil })
        return followed != nil && !failed ? ancestors : nil
    }

    /// Whether a start tag opens the body: any but the root, the head and what goes in the head.
    static func startsBody(_ name: String) -> Bool { !inHead.contains(name) }

    /// Elements with no end tag and no content.
    static let void: Set<String> = [
        "area", "base", "basefont", "bgsound", "br", "col", "embed", "hr", "img", "input", "keygen", "link", "meta", "param",
        "source", "track", "wbr",
    ]

    private enum AdoptionAgency {
        /// The open elements close from this index up.
        case closes(Int)
        /// The end tag is passed over.
        case passedOver
    }

    /// The open elements by name, as `insertion` and `kept` change them.
    private struct Stack {
        var names: [String]

        var current: String? { names.last }

        /// The index of the innermost element named one of `targets`, if no element of `scope`
        /// lies between it and the current node; HTML's "has an element in scope".
        func index(of targets: Set<String>, scope: Set<String>) -> Int? {
            for index in names.indices.reversed() {
                if targets.contains(names[index]) { return index }
                if scope.contains(names[index]) { return nil }
            }
            return nil
        }

        /// The innermost element named `name`; with `sinceMarker`, only above the innermost element
        /// that marks HTML's list of active formatting elements.
        func innermost(_ name: String, sinceMarker: Bool) -> Int? {
            for index in names.indices.reversed() {
                if same(names[index], name) { return index }
                if sinceMarker, markers.contains(names[index]) { return nil }
            }
            return nil
        }

        /// Closes the elements from `index` up. False where HTML would open one of them again: a
        /// formatting element stays in HTML's list of active formatting elements, and is opened
        /// again round what follows, unless the end tag names it (`endTagNamesIt`, for the element
        /// at `index`) or the element that marks the list below it closes too. One marker at most:
        /// HTML clears the list back to the last marker alone.
        mutating func close(from index: Int, endTagNamesIt: Bool = false) -> Bool {
            var marked = 0
            for (offset, name) in names[index...].enumerated() {
                if markers.contains(name) {
                    marked += 1
                } else if formatting.contains(name), marked == 0, !(offset == 0 && endTagNamesIt) {
                    return false
                }
            }
            guard marked <= 1 else { return false }
            names.removeSubrange(index...)
            return true
        }

        /// A start tag of a block closes a paragraph open in button scope.
        mutating func closeParagraph() -> Bool {
            guard let index = index(of: ["p"], scope: buttonScope) else { return true }
            return close(from: index)
        }

        /// A list item, or a term or a description, closes the one open in the list it goes in: the
        /// innermost, unless a block other than `address`, `div` and `p` lies above it.
        mutating func closeListItem(named items: Set<String>) -> Bool {
            for index in names.indices.reversed() {
                if items.contains(names[index]) { return close(from: index) }
                if special.contains(names[index]), !["address", "div", "p"].contains(names[index]) { return true }
            }
            return true
        }

        mutating func generateImpliedEndTags(except kept: Set<String>) {
            while let current, impliedEndTags.contains(current), !kept.contains(current) { names.removeLast() }
        }

        /// HTML's adoption agency for an end tag of the formatting element `name`, where it closes
        /// elements without moving any: nil where a block lies between the element and the current
        /// node, which HTML moves.
        func adoptionAgency(_ name: String) -> AdoptionAgency? {
            // An element before the last marker isn't in the list; HTML reads its end tag as any
            // other, which a marker, being a block, stops.
            guard let index = innermost(name, sinceMarker: true) else { return .passedOver }
            let between = names[(index + 1)...]
            if between.contains(where: defaultScope.contains) { return .passedOver }
            if between.contains(where: special.contains) { return nil }
            return .closes(index)
        }

        /// An end tag HTML gives no rule of its own: it closes the innermost element it names,
        /// unless a block lies between.
        mutating func anyOtherEndTag(_ name: String) -> Int? {
            for index in names.indices.reversed() {
                if same(names[index], name) { return close(from: index) ? names.count : nil }
                if special.contains(names[index]) { return names.count }
            }
            return names.count
        }

        /// A table part: the cell, row or section it closes, and the section or row HTML opens for
        /// it where none is written.
        mutating func insertingTablePart(_ name: String) -> Insertion? {
            guard let index = names.lastIndex(where: tableModes.contains) else { return nil }
            switch names[index] {
            case "td", "th":
                // A cell closes, all inside it.
                guard close(from: index) else { return nil }
            case "colgroup":
                // A column, in a column group.
                return name == "col" ? Insertion(kept: names.count) : nil
            case "caption", "template":
                return nil
            default:
                break
            }
            while let current {
                switch (current, name) {
                case ("tr", "td"), ("tr", "th"),
                     ("tbody", "tr"), ("thead", "tr"), ("tfoot", "tr"),
                     ("table", "caption"), ("table", "colgroup"), ("table", "tbody"), ("table", "thead"), ("table", "tfoot"):
                    return Insertion(kept: names.count)
                case ("tbody", _), ("thead", _), ("tfoot", _):
                    if name == "td" || name == "th" { return Insertion(kept: names.count, implied: ["tr"]) }
                    names.removeLast()
                case ("tr", _):
                    names.removeLast()
                case ("table", "col"):
                    return Insertion(kept: names.count, implied: ["colgroup"])
                case ("table", "tr"):
                    return Insertion(kept: names.count, implied: ["tbody"])
                case ("table", "td"), ("table", "th"):
                    return Insertion(kept: names.count, implied: ["tbody", "tr"])
                default:
                    return nil
                }
            }
            return nil
        }
    }

    /// Names compared by code point, as HTML compares them, not by Swift's canonical equivalence.
    private static func same(_ first: String, _ second: String) -> Bool { first.utf8.elementsEqual(second.utf8) }

    private static func isASCII(_ name: String) -> Bool { name.utf8.allSatisfy { $0 < 0x80 } }

    // MARK: The element kinds of HTML's tree builder

    /// HTML's "special" elements: an end tag of an inline doesn't close past one.
    private static let special: Set<String> = [
        "address", "applet", "area", "article", "aside", "base", "basefont", "bgsound", "blockquote", "body", "br", "button",
        "caption", "center", "col", "colgroup", "dd", "details", "dir", "div", "dl", "dt", "embed", "fieldset", "figcaption",
        "figure", "footer", "form", "frame", "frameset", "h1", "h2", "h3", "h4", "h5", "h6", "head", "header", "hgroup", "hr",
        "html", "iframe", "img", "input", "keygen", "li", "link", "listing", "main", "marquee", "menu", "meta", "nav",
        "noembed", "noframes", "noscript", "object", "ol", "p", "param", "plaintext", "pre", "script", "search", "section",
        "select", "source", "style", "summary", "table", "tbody", "td", "template", "textarea", "tfoot", "th", "thead",
        "title", "tr", "track", "ul", "wbr", "xmp",
    ]

    /// The formatting elements, which HTML opens again where something else closes them.
    private static let formatting: Set<String> = [
        "a", "b", "big", "code", "em", "font", "i", "nobr", "s", "small", "strike", "strong", "tt", "u",
    ]

    /// The elements that put a marker in HTML's list of active formatting elements, and clear the
    /// list back to it when they close.
    private static let markers: Set<String> = ["applet", "caption", "marquee", "object", "td", "template", "th"]

    private static let defaultScope: Set<String> = ["applet", "caption", "html", "marquee", "object", "table", "td", "template", "th"]
    private static let listItemScope = defaultScope.union(["ol", "ul"])
    private static let buttonScope = defaultScope.union(["button"])
    private static let tableScope: Set<String> = ["html", "table", "template"]

    private static let impliedEndTags: Set<String> = ["dd", "dt", "li", "optgroup", "option", "p", "rb", "rp", "rt", "rtc"]
    private static let headings: Set<String> = ["h1", "h2", "h3", "h4", "h5", "h6"]

    /// The start tags that close a paragraph open in button scope, but for the headings and the
    /// list items, which do more. Not `table`, in quirks mode.
    private static let closesParagraph: Set<String> = [
        "address", "article", "aside", "blockquote", "center", "details", "dialog", "dir", "div", "dl", "fieldset", "figcaption",
        "figure", "footer", "form", "header", "hgroup", "hr", "listing", "main", "menu", "nav", "ol", "p", "plaintext", "pre",
        "search", "section", "summary", "ul", "xmp",
    ]

    /// The end tags that close the innermost element they name in scope, and all inside it.
    private static let scopedEndTags: Set<String> = [
        "address", "applet", "article", "aside", "blockquote", "button", "center", "details", "dialog", "dir", "div", "dl", "dd", "dt",
        "fieldset", "figcaption", "figure", "footer", "header", "hgroup", "listing", "main", "marquee", "menu", "nav", "object",
        "ol", "pre", "search", "section", "summary", "ul",
    ]

    private static let tableParts: Set<String> = ["caption", "col", "colgroup", "tbody", "td", "tfoot", "th", "thead", "tr"]
    /// Where an element that is no table part is moved out of the table.
    private static let tableContexts: Set<String> = ["table", "tbody", "tfoot", "thead", "tr"]
    /// The elements that set HTML's insertion mode for a table part.
    private static let tableModes: Set<String> = ["caption", "colgroup", "table", "tbody", "td", "template", "tfoot", "th", "thead", "tr"]
    private static let tableEndTags: Set<String> = ["caption", "table", "tbody", "td", "tfoot", "th", "thead", "tr"]

    /// The start tags whose tree the walk doesn't follow: `image`, which HTML reads as `img`;
    /// frames; a form, whose end tag closes the form wherever it is; and the controls, whose
    /// closing rules are their own. Darkening shows the controls in their own colours anyway.
    private static let notFollowed: Set<String> = ["image", "frame", "frameset", "form", "button", "select", "option", "optgroup"]

    /// The root, the head and what goes in it: none of them opens the body.
    private static let inHead: Set<String> = [
        "html", "head", "base", "basefont", "bgsound", "link", "meta", "noframes", "noscript", "script", "style", "template",
        "title",
    ]
}
