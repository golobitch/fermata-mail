import Foundation

/// The rewrite that darkens an email in dark (spec section 13, "Message bodies"; dark mode plan,
/// call 6), and the style sheet it is shown with. It reads and writes the sanitised HTML alone, so
/// it runs no script and fetches nothing. A darkened email:
///
/// - sits on `content`, and text with no colour of its own is `text` (`styleSheet`);
/// - has black, `windowtext` and the dark greys mail programs write by default turned into `text`;
/// - keeps the hue of any other text colour, lightened until it reads at 4.5:1;
/// - shows links in `accentText`, unless the sender coloured them;
/// - keeps a highlight (a background on a run of text), with the text on it left dark;
/// - has its white and near-white backgrounds dropped, so no text goes light on a white box;
/// - never has an image or a background image changed. Nothing is inverted.
public nonisolated enum BodyDarkening {
    /// The style sheet a darkened email is shown with, from the palette's dark values. It loads
    /// nothing. Tables are told to inherit the colour, since a document with no doctype is in quirks
    /// mode, where a table would start again from black.
    public static let styleSheet = "<style>html{background-color:\(page.cssHex);color:\(PaletteColour.text.dark.cssHex)}"
        + "table{color:inherit}a{color:\(PaletteColour.accentText.dark.cssHex)}</style>"

    /// The email darkened: its colours and backgrounds rewritten in its style attributes, its colour
    /// attributes and its style sheets. Every other byte, images included, is kept as written.
    public static func darkened(_ html: String) -> String {
        var walk = Walk()
        return SanitisedHTML.rewrite(html, tag: { walk.start($0, source: $1) }, endTag: { walk.end($0) },
                                     styleSheet: { sheet in
            let rewritten = CSS.rewriting(sheet: sheet, block: rewrittenRule)
            return rewritten == sheet ? nil : rewritten
        })
    }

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

    /// One rule of a sender's style sheet. Its selector is not matched to the page, so a colour is
    /// made to read on the rule's own background if it keeps one, else on the page. A rule that keeps
    /// a background (a highlight, in a darkened email) and sets no colour is given one that reads on
    /// it, the text left dark as in light where it can be.
    private static func rewrittenRule(_ block: String) -> String? {
        var declarations = Declarations(block)
        let background = declarations.droppingNearWhiteBackground()
        if let own = declarations.colour, own.alpha > 0 {
            let shown = background.map { readable(own, on: $0) } ?? onPage(own)
            if replaces(own, with: shown) { declarations.setColour(shown.cssHex, important: declarations.isColourImportant) }
        } else if let background, declarations.colour == nil {
            declarations.setColour(readable(PaletteColour.text.light, on: background).cssHex, important: false)
        }
        return declarations.isChanged ? declarations.text : nil
    }

    /// The elements open at each tag, so the text on a highlight is known for what it is.
    private struct Walk {
        struct Open {
            let name: String
            /// What the text inside sits on when a highlight lies under it, made opaque; nil on the page.
            let highlight: RGBA?
            /// The colour the text inside had in light, its own or inherited: what text on a
            /// highlight keeps, as far as it reads.
            let lightColour: RGBA
        }

        private var open: [Open] = []

        /// The start tag rewritten, or nil to keep it as written. Only its colour attributes change:
        /// `style`, `bgcolor`, and `font`'s `color` and `body`'s `text`. Its name and every other
        /// byte stay. A tag whose name is not plain ASCII, or is one the sanitiser drops, is never
        /// rewritten; what it paints still counts for the elements inside it.
        mutating func start(_ tag: SanitisedHTML.Tag, source: String) -> String? {
            guard tag.name != "img" else { return nil }
            let parent = open.last
            let attributes = SanitisedHTML.attributes(ofStartTag: source)
            // The sanitiser writes a quote in a value as &quot;, and nothing else.
            let styleText = attributes.first { $0.name == "style" }?.value?.replacing("&quot;", with: "\"") ?? ""
            var style = Declarations(styleText)

            // A white background goes, `bgcolor` with it, since a style's would have hidden it. What
            // still paints is a highlight.
            var dropsBgcolor = false
            var paints = Painted(tag, style: style.parsed).colour
            if let colour = paints, colour.alpha > 0, BodyLookRule.isNearWhite(colour) {
                style.removeBackgroundColours()
                dropsBgcolor = attributes.contains { $0.name == "bgcolor" }
                paints = Painted(style.parsed).colour
            }
            var highlight = parent?.highlight
            if let colour = paints, colour.alpha > 0 {
                highlight = colour.flattened(onto: highlight ?? page)
            } else if tag.name == "mark", paints == nil {
                // WebKit draws a mark on yellow, CSS's Mark.
                highlight = Self.markBackground.flattened(onto: highlight ?? page)
            }

            // A colour attribute counts where the style sets none, as in CSS.
            let colourAttribute = style.colour == nil ? ["font": "color", "body": "text"][tag.name] : nil
            let attributeColour = colourAttribute.flatMap { tag[$0] }.flatMap(Painted.legacyColour)
            let own = (style.colour ?? attributeColour).flatMap { $0.alpha > 0 ? $0 : nil }
            let lightColour = own ?? parent?.lightColour ?? PaletteColour.text.light

            // On a highlight every element's colour is set in its style, over any rule of the
            // sender's: its own colour or the one it had in light, made to read on the highlight,
            // or else whatever it inherits. Elements with no content hold no text.
            var shown: RGBA?
            if !Self.void.contains(tag.name) {
                if let highlight {
                    if let own {
                        shown = readable(own, on: highlight)
                    } else if highlight != parent?.highlight {
                        shown = readable(lightColour, on: highlight)
                    }
                    style.setColour(shown?.cssHex ?? "inherit", important: true)
                } else if let own {
                    shown = onPage(own)
                    if style.colour != nil, replaces(own, with: shown!) {
                        style.setColour(shown!.cssHex, important: style.isColourImportant)
                    }
                }
                open.append(Open(name: tag.name, highlight: highlight, lightColour: lightColour))
            }

            guard Self.isRewritable(tag.name), dropsBgcolor || style.isChanged || (attributeColour != nil && shown != nil) else {
                return nil
            }
            var edits: [(name: String, value: String?)] = []
            if dropsBgcolor { edits.append(("bgcolor", nil)) }
            if let colourAttribute, let attributeColour, let shown, replaces(attributeColour, with: shown),
                attributes.contains(where: { $0.name == colourAttribute }) {
                edits.append((colourAttribute, shown.cssHex))
            }
            if style.isChanged {
                let value = style.text.trimmingCharacters(in: .whitespaces)
                edits.append(("style", value.isEmpty ? nil : value))
            }
            let rewritten = SanitisedHTML.editing(source, edits)
            return rewritten == source ? nil : rewritten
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

        /// An end tag closes the innermost open element of its name, and all inside it.
        mutating func end(_ name: String) {
            if let index = open.lastIndex(where: { $0.name == name }) { open.removeSubrange(index...) }
        }

        /// Elements with no end tag and no content.
        static let void: Set<String> = [
            "area", "base", "basefont", "br", "col", "embed", "hr", "img", "input", "link", "meta", "param", "source", "track", "wbr",
        ]

        private static let markBackground = RGBA(css: "yellow")!
    }
}

/// A style attribute's or a rule's declarations as written, so one can change and the rest stay
/// as they are.
private nonisolated struct Declarations {
    private struct Part {
        /// Lower-cased; empty for a part with no colon.
        let property: String
        /// Trimmed, without `!important`.
        let value: String
        let important: Bool
        let text: String
    }

    private var parts: [Part]
    private(set) var isChanged = false

    init(_ text: String) {
        parts = text.isEmpty ? [] : CSS.split(text, at: [";"]).map { text in
            guard let colon = text.firstIndex(of: ":") else { return Part(property: "", value: "", important: false, text: text) }
            var value = text[text.index(after: colon)...].trimmingCharacters(in: .whitespacesAndNewlines)
            let important = value.lowercased().hasSuffix("!important")
            if important { value = String(value.dropLast("!important".count)).trimmingCharacters(in: .whitespaces) }
            let property = text[..<colon].trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            return Part(property: property, value: value, important: important, text: text)
        }
    }

    var text: String { parts.map(\.text).joined(separator: ";") }

    /// As `CSS.declarations` reads them, for `Painted`.
    var parsed: [CSS.Declaration] {
        parts.filter { !$0.property.isEmpty }.map { CSS.Declaration(property: $0.property, value: $0.value) }
    }

    /// The colour the last `color` sets. `initial` is the default black; `inherit`, `currentColor`
    /// and what can't be read are no colour of its own.
    var colour: RGBA? {
        guard let value = parts.last(where: { $0.property == "color" })?.value else { return nil }
        return value.lowercased() == "initial" ? RGBA(css: "black") : RGBA(css: value)
    }

    var isColourImportant: Bool { parts.last { $0.property == "color" }?.important ?? false }

    /// The colour set in place of the last `color` there was, the others gone; or added at the end.
    mutating func setColour(_ value: String, important: Bool) {
        let text = "color:" + value + (important ? " !important" : "")
        let colours = parts.indices.filter { parts[$0].property == "color" }
        let part = Part(property: "color", value: value, important: important, text: text)
        if let last = colours.last {
            guard colours.count > 1 || parts[last].text.trimmingCharacters(in: .whitespacesAndNewlines) != text else { return }
            parts[last] = Part(property: "color", value: value, important: important,
                               text: String(parts[last].text.prefix { $0.isWhitespace }) + text)
            for index in colours.dropLast().reversed() { parts.remove(at: index) }
        } else if let last = parts.last, last.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            // Before the empty part a closing semicolon leaves.
            parts.insert(part, at: parts.count - 1)
        } else {
            parts.append(part)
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
            part.property == "background-color" || (part.property == "background" && !Painted.isImage(part.value))
        }
        if parts.count != count {
            parts.removeAll { $0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
            isChanged = true
        }
    }
}
