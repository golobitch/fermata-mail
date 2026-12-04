import Foundation
import Synchronization

/// The rewrite that darkens an email in dark (spec section 13, "Message bodies"; dark mode plan,
/// call 6), and the style sheet it is shown with. It reads and writes the sanitised HTML alone, so
/// it runs no script and fetches nothing. A darkened email:
///
/// - sits on `content`, and text with no colour of its own is `text` (`styleSheet`);
/// - has black, `windowtext` and the dark greys mail programs write by default turned into `text`;
/// - keeps the hue of any other text colour, lightened until it reads at 4.5:1;
/// - shows links in `accentText`, unless the sender coloured them;
/// - keeps a highlight (a background on a run of text), with the text on it left dark, whether
///   a style attribute paints it or a rule of the sender's;
/// - has its white and near-white backgrounds dropped, so no text goes light on a white box;
/// - never has an image or a background image changed. Nothing is inverted.
///
/// It darkens only what it can show it reads as the browser does (DM5 fix round 2): markup as the
/// tokenizer reads it, character references, and whether the browser keeps each colour. Where it
/// can't, there is no darkened document, and the email is shown in its own colours. What it
/// writes is checked by a reader of its own (`HTMLTokens`) before it is shown.
public nonisolated enum BodyDarkening {
    /// The style sheet a darkened email is shown with, from the palette's dark values. It loads
    /// nothing. Tables are told to inherit the colour, since a document with no doctype is in quirks
    /// mode, where a table would start again from black.
    public static let styleSheet = "<style>html{background-color:\(page.cssHex);color:\(PaletteColour.text.dark.cssHex)}"
        + "table{color:inherit}a{color:\(PaletteColour.accentText.dark.cssHex)}</style>"

    /// The email darkened: its colours and backgrounds rewritten in its style attributes, its colour
    /// attributes and its style sheets. Every other byte, images included, is kept as written. CSS
    /// is read as the browser reads it (`CSSText`): a declaration is changed or dropped whole, and
    /// the one CSS applies is the one read, `!important` first, of those the browser keeps.
    ///
    /// Nil, so the email is shown in its own colours, where darkening can't read it as the browser
    /// does or can't show that the text it darkens reads:
    /// - markup the tokenizer alone doesn't decide: SVG or MathML, script, `select` and the like;
    /// - a value it must change holding a character reference it doesn't read; a colour or a
    ///   background it can't tell the browser keeps (`CSSValues`), `var()` and `revert` among them;
    ///   or a change that would have to be made where it can't be;
    /// - CSS that may colour text, or what lies under it, in a way darkening doesn't read (DM5 fix
    ///   rounds 4 and 5): a property it doesn't model (`CSSValues.isUnmodelled`), `all` among them;
    ///   `display:contents`, a visibility that shows text inside a hidden highlight, or an opacity
    ///   between none and full; an escape outside a string, but for a hex escape of a character
    ///   outside ASCII; a rule nested in another, keyframes or a starting style;
    /// - an element WebKit draws in colours of its own, a form control or a dialog; a slot, which
    ///   paints no background; a template that attaches a shadow root, which the style sheet
    ///   doesn't reach;
    /// - a block inside a highlight an inline paints, whose text would sit on what lies under the
    ///   highlight in the colour that reads on it (final review, I1);
    /// - markup HTML's tree builder moves or opens again, so the walk can't tell which elements an
    ///   element sits in (`HTMLTreeShape`; the final review's stray end tag, RF-DM-4).
    ///
    /// Nil too if what it wrote doesn't read back as the email's own markup but for colours.
    public static func darkened(_ html: String) -> String? {
        // By its bytes: Swift's `==` takes canonically equivalent bodies, which the browser reads
        // apart ("≮" and "<" with a combining U+0338), as one (DM5 fix round 3).
        let cached: String?? = last.withLock { $0.flatMap { $0.html.hasSameBytes(as: html) ? .some($0.darkened) : nil } }
        if let cached { return cached }
        let darkened = verified(html, rewritten: rewrite(html))
        last.withLock { $0 = (html, darkened) }
        return darkened
    }

    /// The last body darkened, and what came of it: the app asks for the same body when it picks
    /// how to draw it and again when it prepares the page.
    private static let last = Mutex<(html: String, darkened: String?)?>(nil)

    /// `rewritten`, if it keeps `html`'s markup as the browser reads it, but for colours
    /// (`keepsMarkup`).
    static func verified(_ html: String, rewritten: String?) -> String? {
        guard let rewritten, keepsMarkup(html, rewritten) else { return nil }
        return rewritten
    }

    /// Whether `rewritten` has `html`'s tags, attributes, text and comments as the browser reads
    /// them, but for colours, by a reader that shares no code with the walk (`HTMLTokens`).
    static func keepsMarkup(_ html: String, _ rewritten: String) -> Bool {
        HTMLTokens.keepsMarkup(html, rewritten)
    }

    /// The rewrite, unchecked; nil where the walk can't read the email as the browser does.
    private static func rewrite(_ html: String) -> String? {
        // In SVG or MathML, CDATA and a style element's content are markup the tokenizer reads
        // otherwise. Found in ASCII case, as the tokenizer reads a tag's name: "<ſvg" is text.
        guard !containsIgnoringASCIICase(html, "<svg"), !containsIgnoringASCIICase(html, "<math") else {
            return nil
        }
        // What the walk needs to know of the sheets before it starts: whether they set a text fill
        // colour, and which of their rules keep a background (a highlight) and may pick what.
        var failed = false
        var sheetsSetFill = false
        var stylesSetFill = false
        var highlights: [LooseSelector] = []
        var layouts: [LooseSelector] = []
        var rules: [LooseSelector] = []
        let followed = SanitisedHTML.read(html, tag: { tag in
            if tag.style.contains(where: { $0.property == Declarations.fill }) { stylesSetFill = true }
            // WebKit draws a form control, and an open dialog, in its own colours, black on white
            // or on silver, whatever darkening writes round it (probe, DM5 fix round 4); and lays
            // a slot out as its contents alone, with no background under them (round 5).
            if unmodelledElements.contains(tag.name) { failed = true }
            // A declarative shadow root draws its content in a tree of its own, which the darkening
            // style sheet doesn't reach: its links would keep WebKit's blue (DM5 fix round 3).
            if CSSText.same(tag.name, "template"),
                tag.attributes.keys.contains(where: { CSSText.same($0, "shadowrootmode") || CSSText.same($0, "shadowroot") }) {
                failed = true
            }
        }, styleSheet: { sheet in
            let text = CSSText(sheet)
            // An escape anywhere but in a string, in a selector or an at-rule as much as in a
            // block; and keyframes or a starting style, whose colours an animation or a transition
            // shows (DM5 fix round 4).
            if text.escapesOutsideStrings { failed = true }
            if text.atRuleNames().contains(where: { name in animated.contains { CSSText.same($0, name) } }) { failed = true }
            text.selectorRules { selectors, block in
                var declarations = Declarations(text.written(block), attribute: false)
                if declarations.isUnsure { failed = true }
                if declarations.parsed.contains(where: { $0.property == Declarations.fill }) { sheetsSetFill = true }
                rules += LooseSelector.list(selectors)
                if CSSValues.layout(declarations.parsed) != nil { layouts += LooseSelector.list(selectors) }
                if declarations.droppingNearWhiteBackground() != nil { highlights += LooseSelector.list(selectors) }
            }
        })
        guard followed, !failed else { return nil }
        var walk = Walk(sheetsSetFill: sheetsSetFill, highlights: highlights, layouts: layouts, rules: rules)
        let setsFill = sheetsSetFill || stylesSetFill
        let rewritten = SanitisedHTML.rewrite(html, tag: { walk.start($0, source: $1) }, endTag: { walk.end($0) },
                                              styleSheet: { sheet in
            switch rewrittenSheet(sheet, fillIsSet: setsFill) {
            case .keep: return nil
            case .replace(let text): return text
            case .fail:
                failed = true
                return nil
            }
        })
        guard let rewritten, !failed, !walk.failed else { return nil }
        return rewritten
    }

    /// Each element with an `id`, by its id, with the elements the walk opens it in, outermost
    /// first; nil where the walk doesn't follow HTML's tree (`HTMLTreeShape`). An element with no
    /// content written in a table outside its cells, which HTML moves in front of the table, is left
    /// out. For tests, which hold it to WebKit's tree (RF-DM-4).
    static func openElements(ofElementsWithIDsIn html: String) -> [String: [String]]? {
        var walk = Walk(sheetsSetFill: false, highlights: [], layouts: [], rules: [])
        walk.ancestorsByID = [:]
        let followed = SanitisedHTML.rewrite(html, tag: { walk.start($0, source: $1) }, endTag: { walk.end($0) },
                                             styleSheet: { _ in nil })
        return followed != nil && !walk.treeFailed ? walk.ancestorsByID : nil
    }

    /// The elements the walk doesn't model, which the sanitiser keeps: those WebKit draws in
    /// colours of its own style sheet, every form control and the dialog (DM5 fix round 4, ruling
    /// E); and the slot, which its style sheet lays out as `display:contents`, so a background set
    /// on it paints nothing (round 5, ruling A2; probe).
    private static let unmodelledElements: Set<String> = [
        "input", "textarea", "button", "select", "option", "optgroup", "datalist", "output", "meter", "progress", "fieldset", "legend",
        "dialog", "slot",
    ]

    /// The at-rules whose colours show without a rule the walk reads: keyframes, which an
    /// animation plays, and a starting style, which a transition starts from.
    private static let animated = ["keyframes", "-webkit-keyframes", "starting-style"]

    /// What darkening does with one style sheet, one rule, or one tag's style.
    enum Change {
        case keep
        case replace(String)
        /// It can't be darkened as the browser would read it.
        case fail
    }

    /// Whether `text` can be written into a document without being read as anything but what it
    /// says: no markup, no reference, no quote, no comment and no escape, in HTML or CSS. Read by
    /// code point, as the browser reads it: "<" with a combining mark after it is still "<".
    static func isInert(_ text: String) -> Bool {
        let bytes = Array(text.utf8)
        let markup = Array("<>\"'&\\".utf8)
        return !bytes.contains(where: markup.contains)
            && !["--", "/*", "*/"].contains { mark in bytes.indices.contains { bytes[$0...].starts(with: mark.utf8) } }
    }

    /// Whether `text` holds `word`, its ASCII letters in either case, byte for byte otherwise.
    private static func containsIgnoringASCIICase(_ text: String, _ word: String) -> Bool {
        let bytes = Array(text.utf8)
        let wanted = Array(word.utf8).map(lowered)
        guard wanted.count <= bytes.count else { return false }
        return (0...(bytes.count - wanted.count)).contains { start in wanted.indices.allSatisfy { lowered(bytes[start + $0]) == wanted[$0] } }
    }

    private static func lowered(_ byte: UInt8) -> UInt8 { (65...90).contains(byte) ? byte + 32 : byte }

    static let page = PaletteColour.content.dark

    /// The colour with its hue, and its lightness moved only as far as it takes to read at 4.5:1 on
    /// `backdrop`: lighter on a dark backdrop, darker on a light one. Its chroma is lowered only as
    /// far as staying in sRGB needs. A colour that reads already is kept. A colour with alpha is
    /// taken as it showed on the light page. The result is as CSS writes it, eight bits a channel,
    /// so it reads as written.
    static func readable(_ colour: RGBA, on backdrop: RGBA) -> RGBA {
        let colour = written(colour.flattened(onto: lightPage))
        if reads(colour, on: backdrop) { return colour }
        let lab = ColourMath.oklab(of: colour)
        let at = { (lightness: Double) in written(ColourMath.srgb(fitting: OKLab(lightness: lightness, a: lab.a, b: lab.b))) }
        // White or black, whichever reads better on the backdrop; one always reads, at 4.58:1 or more.
        let lighter = ColourMath.contrast(at(1), backdrop) >= ColourMath.contrast(at(0), backdrop)
        var (failing, reading) = (lab.lightness, lighter ? 1.0 : 0.0)
        for _ in 0..<24 {
            let middle = (failing + reading) / 2
            if reads(at(middle), on: backdrop) { reading = middle } else { failing = middle }
        }
        return at(reading)
    }

    /// Black, `windowtext` and the near-neutral dark greys that mail programs write for text with no
    /// colour chosen: chroma under 0.02 and OKLCH lightness under 0.45, as it showed on the light page.
    static func isDefaultDark(_ colour: RGBA) -> Bool {
        let lab = ColourMath.oklab(of: colour.flattened(onto: lightPage))
        return lab.chroma < 0.02 && lab.lightness < 0.45
    }

    private static let lightPage = PaletteColour.content.light

    private static func reads(_ colour: RGBA, on backdrop: RGBA) -> Bool {
        ColourMath.contrast(colour, backdrop) >= 4.5
    }

    /// Rounded to what `cssHex` writes, so the colour checked is the colour drawn.
    private static func written(_ colour: RGBA) -> RGBA {
        let channel = { (value: Double) in (value * 255).rounded() / 255 }
        return RGBA(red: channel(colour.red), green: channel(colour.green), blue: channel(colour.blue))
    }

    /// The colour text takes on the page: `text` for the default dark, else lightened to read.
    private static func onPage(_ colour: RGBA) -> RGBA {
        isDefaultDark(colour) ? PaletteColour.text.dark : readable(colour, on: page)
    }

    /// Whether `shown` has to be written in place of the sender's `own`: a colour that reads already
    /// stays as the sender wrote it. One with alpha is always written, since it would mix with the
    /// dark page rather than the light one it was chosen on.
    private static func replaces(_ own: RGBA, with shown: RGBA) -> Bool {
        own.alpha < 1 || shown != written(own)
    }

    /// A sender's style sheet, rule by rule (`rewrittenRule`). It fails if any rule fails, or if
    /// the sheet as rewritten reads as other rules: other conditions, other selectors, or blocks
    /// other than the ones written.
    private static func rewrittenSheet(_ sheet: String, fillIsSet: Bool) -> Change {
        var failed = false
        var blocks: [String] = []
        let rewritten = CSS.rewriting(sheet: sheet) { block in
            switch rewrittenRule(block, fillIsSet: fillIsSet) {
            case .keep:
                blocks.append(block)
                return nil
            case .replace(let text):
                blocks.append(text)
                return text
            case .fail:
                failed = true
                return nil
            }
        }
        if failed { return .fail }
        if rewritten == sheet { return .keep }
        var read: [String] = []
        CSS.read(sheet: rewritten, rule: { _, block in read.append(block) }, condition: { _ in })
        // Byte for byte, not by Swift's canonical equivalence.
        let same = { (first: [String], second: [String]) in first.count == second.count && zip(first, second).allSatisfy(CSSText.same) }
        return same(read, blocks) && same(CSS.outline(of: rewritten), CSS.outline(of: sheet)) ? .replace(rewritten) : .fail
    }

    /// One rule of a sender's style sheet. A colour is made to read on the page; a text fill
    /// colour, which paints over the colour, the same way.
    ///
    /// A rule that keeps a background paints a highlight, in a darkened email, wherever it applies.
    /// Its colour is made to read on that background, or it is given one, the text left dark as in
    /// light where it can be, and the colour is made important, so it wins over the colours the
    /// walk writes for the page in the styles of the elements the rule may pick (`Walk`). Its text
    /// fill colour, if it sets one or anything does (`fillIsSet`), is made to read or follows the
    /// colour, important too. A transparent colour, text the sender hid, stays as written.
    private static func rewrittenRule(_ block: String, fillIsSet: Bool) -> Change {
        var declarations = Declarations(block, attribute: false)
        guard !declarations.isUnsure else { return .fail }
        guard let background = declarations.droppingNearWhiteBackground() else {
            for property in Declarations.textColours {
                guard let own = declarations.colour(property), own.alpha > 0 else { continue }
                let shown = onPage(own)
                if replaces(own, with: shown) { declarations.set(property, shown.cssHex, important: declarations.isImportant(property)) }
            }
            return declarations.change
        }
        let colour = declarations.colour("color")
        if colour?.alpha != 0 {
            declarations.set("color", readable(colour ?? PaletteColour.text.light, on: background).cssHex, important: true)
        }
        let fill = declarations.colour(Declarations.fill)
        if let fill, fill.alpha > 0 {
            declarations.set(Declarations.fill, readable(fill, on: background).cssHex, important: true)
        } else if fill == nil, fillIsSet || declarations.sets(Declarations.fill) {
            declarations.set(Declarations.fill, "currentcolor", important: true)
        }
        return declarations.change
    }

    /// The elements open at each tag, so the text on a highlight is known for what it is.
    ///
    /// A highlight a style attribute paints (or `bgcolor`, or a `mark`) is certain: the text on it
    /// gets important colours that read on it. One a sender's rule paints may or may not apply,
    /// since the rule's selector isn't matched to the page as the browser matches it. So an
    /// element the rule may pick (`LooseSelector`) keeps, in its style, a colour for where the
    /// rule doesn't apply that the rule's important colour beats where it does
    /// (`rewrittenRule`), and every element inside it follows its colour, `inherit !important`:
    /// the text reads either way.
    private struct Walk {
        struct Open {
            let name: String
            let element: LooseSelector.Element
            /// What the text inside sits on when a highlight lies under it, made opaque; nil on the
            /// page. Under a rule's highlight, what it sits on where the rule doesn't apply.
            let highlight: RGBA?
            /// The colour the text inside had in light, its own or inherited: what text on a
            /// highlight keeps, as far as it reads.
            let lightColour: RGBA
            /// Whether a style here or above sets a text fill colour, which paints over the colour.
            let fills: Bool
            /// Whether a rule's highlight may lie under the text inside.
            let underRule: Bool
            /// Whether the highlight under the text inside, if any, lies under a block opening
            /// inside too: whether whatever paints it is a block.
            let highlightCoversBlocks: Bool
        }

        /// Whether a sender's rule sets a text fill colour, which may pick any element.
        let sheetsSetFill: Bool
        /// The selectors of the sender's rules that keep a background.
        let highlights: [LooseSelector]
        /// The selectors of the sender's rules that set how an element lays out (`CSSValues.layout`).
        let layouts: [LooseSelector]
        /// The selectors of all the sender's rules.
        let rules: [LooseSelector]
        /// The open elements, as HTML's tree builder holds them (`HTMLTreeShape`).
        private var open: [Open] = []
        /// Whether a tag has opened the body, after which `html` and `body` add their attributes to
        /// the elements already open.
        private var bodyStarted = false
        /// Whether a tag couldn't be read or darkened as the browser would read it.
        private(set) var failed = false
        /// Whether `HTMLTreeShape` had no answer for a tag.
        private(set) var treeFailed = false
        /// For `openElements`: each element with an id, with the elements open round it.
        var ancestorsByID: [String: [String]]?

        init(sheetsSetFill: Bool, highlights: [LooseSelector], layouts: [LooseSelector], rules: [LooseSelector]) {
            self.sheetsSetFill = sheetsSetFill
            self.highlights = highlights
            self.layouts = layouts
            self.rules = rules
        }

        /// The start tag rewritten, or nil to keep it as written (`startElement`), once the elements
        /// it closes have closed and those HTML opens for it have opened. The walk fails where
        /// `HTMLTreeShape` doesn't follow HTML (RF-DM-4).
        mutating func start(_ tag: SanitisedHTML.Tag, source: String) -> String? {
            guard let insertion = HTMLTreeShape.insertion(of: tag.name, hasAttributes: !tag.attributes.isEmpty,
                                                          bodyStarted: bodyStarted, open: open.map(\.name)) else {
                failed = true
                treeFailed = true
                return nil
            }
            if HTMLTreeShape.startsBody(tag.name) { bodyStarted = true }
            open.removeSubrange(insertion.kept...)
            for name in insertion.implied { openImplied(name) }
            guard insertion.opens else { return nil }
            if ancestorsByID != nil, !insertion.moved, let id = tag["id"] { ancestorsByID?[id] = open.map(\.name) }
            return startElement(tag, source: source)
        }

        /// An element HTML opens where none is written: a table body, a row or a column group. With
        /// no attributes and no rule of the sender's that may pick it, it takes everything from the
        /// element round it; else it is darkened as one written bare, and the walk fails if that
        /// would need a change, since there is no tag to write it in.
        private mutating func openImplied(_ name: String) {
            let element = LooseSelector.Element(name: name, classes: nil, id: nil)
            if let parent = open.last, !rules.contains(where: { $0.mayPick(element, inside: open.map(\.element)) }) {
                open.append(Open(name: name, element: element, highlight: parent.highlight, lightColour: parent.lightColour,
                                 fills: parent.fills, underRule: parent.underRule, highlightCoversBlocks: parent.highlightCoversBlocks))
            } else if startElement(SanitisedHTML.Tag(name: name, attributes: [:], written: [:]), source: "<\(name)>") != nil {
                failed = true
            }
        }

        /// The start tag of an element that opens, rewritten, or nil to keep it as written. Only its
        /// colour attributes change: `style`, `bgcolor`, and `font`'s `color` and `body`'s `text`.
        /// Its name and every other byte stay. A tag whose name is not plain ASCII, or is one the
        /// sanitiser drops, is never rewritten; what it paints still counts for the elements inside
        /// it, and if it would have to change, the walk fails. So it does if a value it reads holds
        /// a character reference it doesn't read as the browser does, or a colour the browser may or
        /// may not keep.
        private mutating func startElement(_ tag: SanitisedHTML.Tag, source: String) -> String? {
            guard tag.name != "img" else {
                // An image is never changed; a style that may paint round it in a way darkening
                // doesn't read, a shadow or a filter, still leaves the email in its own colours.
                if Declarations(tag.written["style"] ?? "", attribute: true).isUnsure { failed = true }
                return nil
            }
            let parent = open.last
            let attributes = SanitisedHTML.attributes(ofStartTag: source)
            let colourAttribute = ["font": "color", "body": "text"][tag.name]
            let read = ["style", "bgcolor"] + (colourAttribute.map { [$0] } ?? []) + (highlights.isEmpty ? [] : ["class", "id"])
            if read.contains(where: { !HTMLReferences.isPlain(tag.written[$0] ?? "") }) { failed = true }
            let styleAttribute = attributes.first { $0.name == "style" }
            var style = Declarations(styleAttribute?.value ?? "", attribute: true)
            if style.isUnsure { failed = true }
            let element = LooseSelector.Element(name: tag.name, classes: tag["class"], id: tag["id"])

            // WebKit paints an inline's background behind its own lines alone, so a block inside a
            // highlight an inline paints sits on what lies under the highlight, in the colour that
            // reads on the highlight (final review, I1). Such a block, or one that may be, leaves
            // the email in its own colours.
            let layout = layouts.contains(where: { $0.mayPick(element, inside: open.map(\.element)) })
                ? .unsure : CSSValues.layout(style.parsed) ?? Self.layout(byName: tag.name)
            if let parent, parent.highlight != nil || parent.underRule, !parent.highlightCoversBlocks, layout != .inline,
                !Self.void.contains(tag.name) {
                failed = true
            }

            // A white background goes, `bgcolor` with it, since a style's would have hidden it. What
            // still paints is a highlight.
            var dropsBgcolor = false
            var paints = Painted(tag, style: style.parsed, exactly: true).colour
            if let colour = paints, colour.alpha > 0, BodyLookRule.isNearWhite(colour) {
                style.removeBackgroundColours()
                dropsBgcolor = attributes.contains { $0.name == "bgcolor" }
                paints = Painted(style.parsed).colour
            }
            var highlight = parent?.highlight
            var paintsHere = false
            if let colour = paints, colour.alpha > 0 {
                highlight = colour.flattened(onto: highlight ?? page)
                paintsHere = true
            } else if tag.name == "mark", paints == nil {
                // WebKit draws a mark on yellow, CSS's Mark.
                highlight = Self.markBackground.flattened(onto: highlight ?? page)
                paintsHere = true
            }

            // A rule that keeps a background may pick it. The rule's background shows unless the
            // style sets one, over `bgcolor` and a mark's; the rule's colour wins unless the style's
            // is important.
            let picked = !Self.void.contains(tag.name)
                && highlights.contains { $0.mayPick(element, inside: open.map(\.element)) }
            let styleSetsBackground = Painted(style.parsed).setsColour
            let underRuleHere = picked && !styleSetsBackground
            let inRule = parent?.underRule == true

            // A colour attribute counts where the style sets none, as in CSS.
            let attributeColour = style.colour == nil ? colourAttribute.flatMap { tag[$0] }.flatMap(Painted.browserLegacyColour) : nil
            let own = (style.colour ?? attributeColour).flatMap { $0.alpha > 0 ? $0 : nil }
            let lightColour = own ?? parent?.lightColour ?? PaletteColour.text.light
            let ownFill = style.colour(Declarations.fill).flatMap { $0.alpha > 0 ? $0 : nil }
            let fills = style.colour(Declarations.fill) != nil || parent?.fills == true
            let followsFill = ownFill != nil || parent?.fills == true || sheetsSetFill

            // On a highlight every element's colour is set in its style, over any rule of the
            // sender's: its own colour or the one it had in light, made to read on the highlight,
            // or else whatever it inherits. A text fill colour is made to read there too, or told to
            // follow the colour. Elements with no content hold no text.
            var shown: RGBA?
            var underRule = false
            if !Self.void.contains(tag.name) {
                if underRuleHere {
                    // A rule's highlight, where it applies; else what lies under it. The colour for
                    // there is not important, so the rule's wins where it applies.
                    underRule = true
                    if let highlight, paintsHere || !inRule {
                        if let own {
                            shown = readable(own, on: highlight)
                        } else if highlight != parent?.highlight {
                            shown = readable(lightColour, on: highlight)
                        }
                        style.set("color", shown?.cssHex ?? "inherit", important: false)
                        setFill(&style, ownFill.map { readable($0, on: highlight) }, follows: followsFill, important: false)
                    } else if inRule {
                        style.set("color", "inherit", important: false)
                        setFill(&style, nil, follows: followsFill, important: false)
                    } else {
                        if let own {
                            shown = onPage(own)
                            if style.colour != nil, replaces(own, with: shown!) || style.isImportant("color") {
                                style.set("color", shown!.cssHex, important: false)
                            }
                        }
                        if let ownFill, case let fill = onPage(ownFill), replaces(ownFill, with: fill) || style.isImportant(Declarations.fill) {
                            style.set(Declarations.fill, fill.cssHex, important: false)
                        }
                    }
                } else if inRule, !paintsHere {
                    // Inside a rule's highlight, or in a style that hides the rule's background
                    // while its colour still applies: the colour of the element outside.
                    underRule = true
                    style.set("color", "inherit", important: true)
                    setFill(&style, nil, follows: followsFill, important: true)
                } else if let highlight {
                    if let own {
                        shown = readable(own, on: highlight)
                    } else if highlight != parent?.highlight {
                        shown = readable(lightColour, on: highlight)
                    }
                    style.set("color", shown?.cssHex ?? "inherit", important: true)
                    setFill(&style, ownFill.map { readable($0, on: highlight) }, follows: followsFill, important: true)
                } else if picked {
                    // On the page, in a style that hides the rule's background: its colour wins
                    // over the rule's.
                    shown = own.map(onPage)
                    style.set("color", shown?.cssHex ?? "inherit", important: true)
                    setFill(&style, ownFill.map(onPage), follows: followsFill, important: true)
                } else {
                    if let own {
                        shown = onPage(own)
                        if style.colour != nil, replaces(own, with: shown!) {
                            style.set("color", shown!.cssHex, important: style.isImportant("color"))
                        }
                    }
                    if let ownFill, case let fill = onPage(ownFill), replaces(ownFill, with: fill) {
                        style.set(Declarations.fill, fill.cssHex, important: style.isImportant(Declarations.fill))
                    }
                }
                // The element that paints the highlight here is this one, where it paints, or where a
                // rule's may; else the one that painted it round it.
                let isBlock = layout == .block
                let covers = paintsHere ? isBlock : underRuleHere ? isBlock && parent?.highlightCoversBlocks != false
                    : parent?.highlightCoversBlocks ?? true
                open.append(Open(name: tag.name, element: element, highlight: highlight, lightColour: lightColour, fills: fills,
                                 underRule: underRule, highlightCoversBlocks: covers))
            }

            var edits: [(name: String, value: String?)] = []
            if dropsBgcolor { edits.append(("bgcolor", nil)) }
            if let colourAttribute, let attributeColour, let shown, replaces(attributeColour, with: shown),
                attributes.contains(where: { $0.name == colourAttribute }) {
                edits.append((colourAttribute, shown.cssHex))
            }
            if style.isChanged {
                // The style as rewritten must read as the declarations darkening made, in a value
                // the sanitiser quoted, with nothing it added read as anything else.
                guard styleAttribute.map({ $0.value == nil || $0.isDoubleQuoted }) ?? true, case .replace(let text) = style.change else {
                    failed = true
                    return nil
                }
                // Trimmed of HTML's and CSS's whitespace alone: a no-break space is part of a name.
                let value = CSSText.trimmed(text)
                edits.append(("style", value.isEmpty ? nil : value))
            }
            guard !edits.isEmpty else { return nil }
            guard Self.isRewritable(tag.name), let rewritten = SanitisedHTML.editing(source, edits) else {
                failed = true
                return nil
            }
            return rewritten == source ? nil : rewritten
        }

        /// The text fill colour set to `colour`; or, where the element sets one or may inherit or
        /// be given one (`follows`), told to follow the colour.
        private func setFill(_ style: inout Declarations, _ colour: RGBA?, follows: Bool, important: Bool) {
            if let colour {
                style.set(Declarations.fill, colour.cssHex, important: important)
            } else if follows {
                style.set(Declarations.fill, "currentcolor", important: important)
            }
        }

        /// A name of plain ASCII letters, digits, "-" and ":", starting with a letter, that the
        /// sanitiser keeps: the only tags the rewrite touches.
        static func isRewritable(_ name: String) -> Bool {
            guard let first = name.unicodeScalars.first, ("a"..."z").contains(first) else { return false }
            return name.unicodeScalars.allSatisfy { ("a"..."z").contains($0) || ("0"..."9").contains($0) || $0 == "-" || $0 == ":" }
                && !droppedBySanitiser.contains(name)
        }

        /// What the sanitiser takes out, and the elements whose own attributes darkening never needs.
        private static let droppedBySanitiser: Set<String> = [
            "script", "iframe", "object", "noembed", "noframes", "form", "base", "link", "embed", "noscript", "plaintext",
            "meta", "style",
        ]

        /// An end tag closes what HTML's tree builder closes for it (`HTMLTreeShape`): an element of
        /// its name, the same code points, and all inside it, where nothing HTML stops at lies
        /// between; else nothing. The walk fails where HTML would rebuild the tree.
        mutating func end(_ name: String) {
            guard let kept = HTMLTreeShape.kept(afterEndTag: name, open: open.map(\.name)) else {
                failed = true
                treeFailed = true
                return
            }
            open.removeSubrange(kept...)
        }

        /// How WebKit's own style sheet lays an element out: the blocks, list items and table parts
        /// (`BodyLookRule.blocks`), and the others it makes blocks or inline blocks, as blocks; ruby,
        /// whose text sits above its line, unsure; any other, an unknown name included, inline.
        static func layout(byName name: String) -> CSSValues.Layout {
            if laidOutAsBlocks.contains(name) { return .block }
            return ["ruby", "rb", "rt", "rtc"].contains(name) ? .unsure : .inline
        }

        private static let laidOutAsBlocks = BodyLookRule.blocks.union([
            "dir", "listing", "plaintext", "xmp", "search", "form", "frameset", "frame", "dialog", "optgroup", "option", "marquee",
            "meter", "progress",
        ])

        /// Elements with no end tag and no content.
        static let void = HTMLTreeShape.void

        private static let markBackground = RGBA(css: "yellow")!
    }
}

/// A style attribute's or a rule's declarations as written, so one can change and the rest stay
/// as they are. They are read as the browser reads them (`CSSText`), so each part is one
/// declaration to the browser too: dropping or changing one leaves the others as they were.
private nonisolated struct Declarations {
    /// The properties that colour text: a text fill colour paints over the colour.
    static let textColours = ["color", fill]
    static let fill = "-webkit-text-fill-color"

    private struct Part {
        let declaration: CSS.Declaration
        /// As written, or as darkening wrote it.
        let text: String
        /// Whether the browser keeps it (`CSSValues`); one it drops counts for nothing.
        let validity: CSSValidity

        init(_ declaration: CSS.Declaration, text: String) {
            self.declaration = declaration
            self.text = text
            validity = CSSValues.validity(of: declaration)
        }

        var isKept: Bool { validity == .valid }
    }

    private var parts: [Part]
    /// Whether text added at the end is read on its own. Where the text as written ends in a
    /// comment, a string or a bracket left open, a declaration is added at the start instead.
    private let endsClean: Bool
    private let attribute: Bool
    private(set) var isChanged = false
    /// Whether a declaration darkening reads may or may not be kept by the browser, which
    /// darkening can't tell; or the text may be read otherwise than darkening reads it: an escape
    /// outside a string, or a rule nested in it (DM5 fix round 4).
    let isUnsure: Bool
    /// Whether darkening wrote text that could be read as something else (`isInert`).
    private var wroteUnsafe = false

    /// `text` as written; a style attribute's has its character references decoded to be read.
    init(_ text: String, attribute: Bool) {
        let read = CSSText(text, references: attribute)
        endsClean = read.endsClean
        self.attribute = attribute
        parts = text.isEmpty ? [] : read.declarations().map { Part($0.declaration, text: read.written($0.source)) }
        // A "{" outside a string or a comment opens a rule nested in the block, which CSS nesting
        // applies; a style attribute's is dropped, as darkening can't show it would be.
        let nests = read.characters.contains { $0.delimits && $0.scalar == "{" }
        isUnsure = parts.contains { $0.validity == .unknown } || read.escapesOutsideStrings || nests
    }

    var text: String { parts.map(\.text).joined(separator: ";") }

    /// What darkening does with them: keep them as written, write them as changed, or fail where
    /// what it would write doesn't read back as the declarations it made, or wrote text that
    /// isn't inert.
    var change: BodyDarkening.Change {
        guard isChanged else { return .keep }
        // A part holding nothing, as a closing ";" or an empty style leaves, says nothing.
        let saysSomething = { (declaration: CSS.Declaration) in !declaration.property.isEmpty || !declaration.value.isEmpty }
        let read = CSSText(text, references: attribute).declarations().map(\.declaration).filter(saysSomething)
        let made = parts.map(\.declaration).filter(saysSomething)
        let readsBack = read.count == made.count && zip(read, made).allSatisfy { read, made in
            CSSText.same(read.property, made.property) && CSSText.same(read.value, made.value) && read.important == made.important
        }
        return readsBack && !wroteUnsafe ? .replace(text) : .fail
    }

    /// As `CSS.declarations` reads them, of those the browser keeps, for `Painted`.
    var parsed: [CSS.Declaration] { parts.filter(\.isKept).map(\.declaration).filter { !$0.property.isEmpty } }

    /// The colour the declaration CSS applies of `property` sets: of those the browser keeps, the
    /// last important one, else the last (N3). For `color`, `initial` is the default black;
    /// `inherit`, `currentColor` and what can't be read are no colour of its own.
    func colour(_ property: String) -> RGBA? {
        guard let value = CSS.winning(property, in: parsed)?.value else { return nil }
        if CSSText.asciiLowercased(value) == "initial" { return property == "color" ? RGBA(css: "black") : nil }
        return Painted.colour(value)
    }

    var colour: RGBA? { colour("color") }

    func isImportant(_ property: String) -> Bool { CSS.winning(property, in: parsed)?.important ?? false }

    func sets(_ property: String) -> Bool { parsed.contains { $0.property == property } }

    /// `property` set to `value` in place of the declaration CSS applies, the others of that
    /// property gone, dropped ones too; or added.
    mutating func set(_ property: String, _ value: String, important: Bool) {
        let text = property + ":" + value + (important ? " !important" : "")
        if !BodyDarkening.isInert(text) { wroteUnsafe = true }
        let declaration = CSS.Declaration(property: property, value: value, important: important)
        let all = parts.indices.filter { CSSText.same(parts[$0].declaration.property, property) }
        let kept = all.filter { parts[$0].isKept }
        if let applied = kept.last(where: { parts[$0].declaration.important }) ?? kept.last ?? all.last {
            guard all.count > 1 || !CSSText.same(CSSText.trimmed(parts[applied].text), text) else { return }
            let leading = String(String.UnicodeScalarView(parts[applied].text.unicodeScalars.prefix(while: CSSText.isWhitespace)))
            parts[applied] = Part(declaration, text: leading + text)
            for index in all.reversed() where index != applied { parts.remove(at: index) }
        } else if !endsClean {
            parts.insert(Part(declaration, text: text), at: 0)
        } else if let last = parts.last, CSSText.trimmed(last.text).isEmpty {
            // Before the empty part a closing semicolon leaves.
            parts.insert(Part(declaration, text: text), at: parts.count - 1)
        } else {
            parts.append(Part(declaration, text: text))
        }
        isChanged = true
    }

    /// A white or near-white background colour dropped. What the declarations still paint after,
    /// made opaque on the page; nil if nothing.
    mutating func droppingNearWhiteBackground() -> RGBA? {
        var paints = Painted(parsed).colour
        if let colour = paints, colour.alpha > 0, BodyLookRule.isNearWhite(colour) {
            removeBackgroundColours()
            paints = Painted(parsed).colour
        }
        return paints.flatMap { $0.alpha > 0 ? $0.flattened(onto: BodyDarkening.page) : nil }
    }

    /// Every background colour gone: `background-color`, and the `background` shorthand where it
    /// holds no image. A shorthand with an image stays as written.
    mutating func removeBackgroundColours() {
        let count = parts.count
        parts.removeAll { part in
            part.declaration.property == "background-color" || (part.declaration.property == "background" && !Painted.isImage(part.declaration.value))
        }
        if parts.count != count {
            parts.removeAll { CSSText.trimmed($0.text).isEmpty }
            isChanged = true
        }
    }
}
