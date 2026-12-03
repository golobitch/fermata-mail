import Foundation

/// How an email shows in dark (spec section 13, "Message bodies"). In light, nothing changes.
public nonisolated enum BodyLook: Equatable, Sendable {
    /// Plain text, or HTML that sets no background of its own: drawn on `content`.
    case darkened
    /// It sets a background of its own, so it shows as the sender made it, on a light page.
    case ownColours(OwnColoursReason)
    /// It declares a dark version of its own, which is shown.
    case ownDark
}

/// What made the rule keep an email in its own colours: the first background it met.
public nonisolated enum OwnColoursReason: String, Sendable, CaseIterable {
    /// `bgcolor` or a background style on the body, a table, a cell or a block.
    case backgroundColour
    case backgroundImage
    /// A background set in a `<style>` block.
    case styleRule
}

/// The rule that sorts an email into one of the three looks, read from its sanitised HTML
/// (plan call 5): its attributes, inline styles and `<style>` text. It runs no script and
/// fetches nothing.
public nonisolated enum BodyLookRule {
    /// A dark version of its own wins over colours of its own. Otherwise the first background
    /// on a block that is an image, or a colour that is not white or near-white, keeps the
    /// email in its own colours. Anything else is darkened.
    public static func look(ofSanitisedHTML html: String) -> BodyLook {
        var reader = Reader()
        SanitisedHTML.read(html, tag: { reader.read($0) }, styleSheet: { reader.read(sheet: $0) })
        return reader.look
    }

    /// The rule fed one document's tags and style sheets as they come, so the body report can
    /// read a body once for both its look and its writing program.
    struct Reader {
        private var ownDark = false
        private var ownColours: OwnColoursReason?

        var look: BodyLook {
            if ownDark { return .ownDark }
            return ownColours.map(BodyLook.ownColours) ?? .darkened
        }

        mutating func read(_ tag: SanitisedHTML.Tag) {
            let style = tag["style"].map(CSS.declarations) ?? []
            if declaresDarkVersion(tag) || style.contains(where: isDarkColourScheme) { ownDark = true }
            if ownColours == nil, blocks.contains(tag.name) { ownColours = Painted(tag, style: style).reason }
        }

        mutating func read(sheet: String) {
            CSS.read(sheet: sheet) { selectors, block in
                let declarations = CSS.declarations(block)
                if declarations.contains(where: isDarkColourScheme) { ownDark = true }
                if ownColours == nil, selectsABlock(selectors), Painted(declarations).reason != nil { ownColours = .styleRule }
            } condition: { prelude in
                if prelude.lowercased().filter({ !$0.isWhitespace }).contains("prefers-color-scheme:dark") { ownDark = true }
            }
        }
    }

    /// Relative luminance of at least 0.9, and OKLCH chroma under 0.02 (plan call 5). Either may
    /// move once the owner has read the body report on their mail (gate 2).
    static let nearWhiteLuminance = 0.9
    static let nearWhiteChroma = 0.02

    /// White, or close enough that a darkened email can drop it. A colour with alpha is taken as
    /// it shows on the light page, which is white.
    public static func isNearWhite(_ colour: RGBA) -> Bool {
        let seen = colour.flattened(onto: lightPage)
        return ColourMath.relativeLuminance(of: seen) >= nearWhiteLuminance && ColourMath.oklab(of: seen).chroma < nearWhiteChroma
    }

    private static let lightPage = RGBA(red: 1, green: 1, blue: 1)

    /// Elements that lay out as blocks, so a background on one paints part of the page: "the
    /// body, a table, a cell or any block". A background on any other element, such as `span`,
    /// `font`, `a`, `b`, `i`, `u`, `em`, `strong` or `mark`, colours a run of text: a highlight.
    static let blocks: Set<String> = [
        "html", "body", "table", "thead", "tbody", "tfoot", "tr", "td", "th", "caption", "colgroup", "col",
        "div", "p", "center", "section", "article", "header", "footer", "main", "aside", "nav", "blockquote", "pre",
        "ul", "ol", "li", "dl", "dt", "dd", "h1", "h2", "h3", "h4", "h5", "h6", "hr", "figure", "figcaption",
        "address", "fieldset", "legend", "details", "summary", "menu", "hgroup",
    ]

    /// A `color-scheme` or `supported-color-schemes` meta tag that includes dark.
    private static func declaresDarkVersion(_ tag: SanitisedHTML.Tag) -> Bool {
        guard tag.name == "meta", let name = tag["name"]?.trimmingCharacters(in: .whitespaces).lowercased() else { return false }
        return ["color-scheme", "supported-color-schemes"].contains(name) && includesDark(tag["content"] ?? "")
    }

    /// The same in CSS, in a style attribute or a style sheet.
    private static func isDarkColourScheme(_ declaration: CSS.Declaration) -> Bool {
        ["color-scheme", "supported-color-schemes"].contains(declaration.property) && includesDark(declaration.value)
    }

    private static func includesDark(_ schemes: String) -> Bool {
        CSS.tokens(schemes.lowercased()).contains("dark")
    }

    /// Whether any selector of a rule may pick a block: its last part names a block element, or
    /// no element at all (`.hero`, `#main`, `:root`, `*`). `a.button` or `span.tag` pick text.
    private static func selectsABlock(_ selectors: String) -> Bool {
        selectors.split(separator: ",").contains { selector in
            let last = selector.split(whereSeparator: { $0.isWhitespace || ">+~".contains($0) }).last ?? ""
            let element = last.prefix { $0.isLetter || $0.isNumber || $0 == "-" }.lowercased()
            return element.isEmpty || blocks.contains(element)
        }
    }
}

/// What one element or one style rule paints behind itself. As in CSS, a later declaration wins,
/// the `background` shorthand sets both the colour and the image, and a style wins over the
/// `bgcolor` and `background` attributes.
private nonisolated struct Painted {
    var image: Bool?
    var colour: RGBA?
    var setsColour = false

    init(_ declarations: [CSS.Declaration]) {
        for declaration in declarations {
            switch declaration.property {
            case "background":
                image = Self.isImage(declaration.value)
                colour = CSS.tokens(declaration.value).lazy.compactMap { RGBA(css: $0) }.first
                setsColour = true
            case "background-color":
                if let parsed = RGBA(css: declaration.value) {
                    colour = parsed
                    setsColour = true
                }
            case "background-image":
                image = Self.isImage(declaration.value)
            default:
                break
            }
        }
    }

    init(_ tag: SanitisedHTML.Tag, style: [CSS.Declaration]) {
        self.init(style)
        if image == nil { image = !(tag["background"] ?? "").trimmingCharacters(in: .whitespaces).isEmpty }
        if !setsColour { colour = tag["bgcolor"].flatMap(Self.legacyColour) }
    }

    /// An image always counts; a colour counts unless it is white or near-white.
    var reason: OwnColoursReason? {
        if image == true { return .backgroundImage }
        if let colour, !BodyLookRule.isNearWhite(colour) { return .backgroundColour }
        return nil
    }

    private static func isImage(_ value: String) -> Bool {
        let value = value.lowercased()
        return value.contains("url(") || value.contains("gradient(")
    }

    /// `bgcolor` as browsers still read it, with or without the hash.
    private static func legacyColour(_ value: String) -> RGBA? {
        let value = value.trimmingCharacters(in: .whitespaces)
        return RGBA(css: value) ?? RGBA(hexDigits: Substring(value)).flatMap { [3, 6].contains(value.count) ? $0 : nil }
    }
}
