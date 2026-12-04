import Foundation
import Synchronization

/// How an email shows in dark (spec section 13, "Message bodies"). In light, nothing changes.
public nonisolated enum BodyLook: Equatable, Sendable {
    /// Plain text, or HTML that sets no background of its own: drawn on `content`.
    case darkened
    /// It sets a background of its own, so it shows as the sender made it, on a light page.
    case ownColours(OwnColoursReason)
    /// It declares a dark version of its own, which is shown.
    case ownDark
}

/// How a body is drawn (spec section 13; plan calls 4 and 7). In light every body is drawn as
/// sent; in dark its look decides. `BodyPolicy.document(for:drawn:…)` prepares the document for
/// each. "Show original" draws a darkened email `.ownColours` (DM6, `showingOriginal(_:)`).
public nonisolated enum BodyDrawing: Equatable, Sendable {
    /// In light: the document as it was before dark mode, byte for byte (RF-DM-1).
    case light
    /// In dark: rewritten by `BodyDarkening`, in a web view that follows the app.
    case darkened
    /// In dark: as the sender made it, in a light web view on a light page, with
    /// `ownColoursLine` under it when the rule chose it.
    case ownColours
    /// In dark: as sent, in a web view that follows the app, so its own dark version shows.
    case ownDark

    public init(_ look: BodyLook, in appearance: Appearance) {
        switch (appearance, look) {
        case (.light, _): self = .light
        case (.dark, .darkened): self = .darkened
        case (.dark, .ownColours): self = .ownColours
        case (.dark, .ownDark): self = .ownDark
        }
    }

    /// As the rule sorts the email. In light the rule isn't read. An email the rule would darken
    /// that darkening can't read as the browser does is shown in its own colours (DM5 fix round 2).
    ///
    /// The drawing of the last body asked for is remembered (final review, M1): the reading pane
    /// and the body view both ask on every render, and the pane is made again for each snapshot
    /// the store sends.
    public init(ofSanitisedHTML html: String, in appearance: Appearance) {
        guard appearance == .dark else {
            self = .light
            return
        }
        // By its bytes, as darkening remembers its last body (`BodyDarkening.darkened`).
        let remembered = Self.last.withLock { $0.flatMap { $0.html.hasSameBytes(as: html) ? $0.drawing : nil } }
        if let remembered {
            self = remembered
            return
        }
        let ruled = BodyDrawing(BodyLookRule.look(ofSanitisedHTML: html), in: appearance)
        let drawing = ruled == .darkened && BodyDarkening.darkened(html) == nil ? .ownColours : ruled
        Self.last.withLock { $0 = (html, drawing) }
        self = drawing
    }

    /// The last body drawn in dark, and how.
    private static let last = Mutex<(html: String, drawing: BodyDrawing)?>(nil)

    /// The drawing once the person asks for an email's original colours (DM6, "Show original"): a
    /// darkened body is drawn in its own colours on the light page instead. Any other stays as it
    /// is, so the choice changes nothing in light, nor for mail the rule already shows as sent.
    public func showingOriginal(_ original: Bool) -> BodyDrawing {
        original && self == .darkened ? .ownColours : self
    }

    /// The appearance the body's web view draws in: light on the light page, else the app's.
    public var appearance: Appearance {
        switch self {
        case .light, .ownColours: .light
        case .darkened, .ownDark: .dark
        }
    }

    /// The line under an email in its own colours (DarkOriginal.dc.html), word for word.
    public static let ownColoursLine = "This email sets its own colours, so Fermata shows it as the sender made it."
}

extension String {
    /// Whether `other` is this text byte for byte, in UTF-8. Swift's `==` takes canonically
    /// equivalent text, which the browser reads apart, as one (DM5 fix round 3); and comparing
    /// bytes at once keeps a remembered body cheap to find in a Debug build too (final review, M1).
    nonisolated func hasSameBytes(as other: String) -> Bool {
        var (first, second) = (self, other)
        return first.withUTF8 { one in
            second.withUTF8 { two in one.count == two.count && (one.isEmpty || memcmp(one.baseAddress!, two.baseAddress!, one.count) == 0) }
        }
    }
}

/// What made the rule keep an email in its own colours: the first background it met.
public nonisolated enum OwnColoursReason: String, Sendable, CaseIterable {
    /// `bgcolor` or a background style on the body, a table, a cell or a block.
    case backgroundColour
    case backgroundImage
    /// A background set in a `<style>` block.
    case styleRule
}

/// What counts as near-white, so a darkened email can drop it: a colour on the light page with
/// relative luminance of at least `luminance` and OKLCH chroma under `chroma` (plan call 5). The
/// standard limits may move once the owner has read the body report on their mail (gate 2); the
/// report shows what moving each would do.
public nonisolated struct NearWhiteLimits: Hashable, Sendable {
    public var luminance: Double
    public var chroma: Double

    public init(luminance: Double = 0.9, chroma: Double = 0.02) {
        self.luminance = luminance
        self.chroma = chroma
    }

    /// Luminance at least 0.9, chroma under 0.02.
    public static let standard = NearWhiteLimits()
}

/// The rule that sorts an email into one of the three looks, read from its sanitised HTML
/// (plan call 5): its attributes, inline styles and `<style>` text. It runs no script and
/// fetches nothing.
public nonisolated enum BodyLookRule {
    /// A dark version of its own wins over colours of its own. Otherwise the first background
    /// on a block that is an image, or a colour that is not white or near-white, keeps the
    /// email in its own colours. Anything else is darkened. `limits` say what near-white is.
    public static func look(ofSanitisedHTML html: String, nearWhite limits: NearWhiteLimits = .standard) -> BodyLook {
        var reader = Reader(limits: [limits])
        SanitisedHTML.read(html, tag: { reader.read($0) }, styleSheet: { reader.read(sheet: $0) })
        return reader.looks[0]
    }

    /// The rule fed one document's tags and style sheets as they come, so the body report can
    /// read a body once for its look, its writing program, and its look under other limits.
    struct Reader {
        /// What near-white is, once for each look wanted.
        let limits: [NearWhiteLimits]
        private var ownDark = false
        /// The first background that counts under each of `limits`.
        private var ownColours: [OwnColoursReason?]

        init(limits: [NearWhiteLimits] = [.standard]) {
            self.limits = limits
            ownColours = Array(repeating: nil, count: limits.count)
        }

        /// The look under each of `limits`, in their order.
        var looks: [BodyLook] {
            ownColours.map { reason in ownDark ? .ownDark : reason.map(BodyLook.ownColours) ?? .darkened }
        }

        mutating func read(_ tag: SanitisedHTML.Tag) {
            let style = tag.style
            if declaresDarkVersion(tag) || style.contains(where: isDarkColourScheme) { ownDark = true }
            guard ownColours.contains(nil), blocks.contains(tag.name) else { return }
            let painted = Painted(tag, style: style)
            for index in ownColours.indices where ownColours[index] == nil {
                ownColours[index] = painted.reason(limits[index])
            }
        }

        mutating func read(sheet: String) {
            CSS.read(sheet: sheet) { selectors, block in
                let declarations = CSS.declarations(block)
                if declarations.contains(where: isDarkColourScheme) { ownDark = true }
                guard ownColours.contains(nil), selectsABlock(selectors) else { return }
                let painted = Painted(declarations)
                for index in ownColours.indices where ownColours[index] == nil && painted.reason(limits[index]) != nil {
                    ownColours[index] = .styleRule
                }
            } condition: { prelude in
                if prelude.lowercased().filter({ !$0.isWhitespace }).contains("prefers-color-scheme:dark") { ownDark = true }
            }
        }
    }

    /// Whether the email says itself which colour schemes it supports, whatever it says: a meta
    /// tag, or the property in a style attribute or a style sheet, by either name. WebKit reads
    /// both names, and of the meta tags the first in the document wins.
    static func saysItsColourSchemes(ofSanitisedHTML html: String) -> Bool {
        var says = false
        SanitisedHTML.read(html, tag: { tag in
            if namesColourSchemes(tag) { says = true }
            if tag.style.contains(where: { colourSchemeNames.contains($0.property) }) { says = true }
        }, styleSheet: { sheet in
            CSS.read(sheet: sheet) { _, block in
                if CSS.declarations(block).contains(where: { colourSchemeNames.contains($0.property) }) { says = true }
            } condition: { _ in }
        })
        return says
    }

    /// The meta tag's and the property's name, and the older one WebKit still reads.
    private static let colourSchemeNames: Set<String> = ["color-scheme", "supported-color-schemes"]

    private static func namesColourSchemes(_ tag: SanitisedHTML.Tag) -> Bool {
        guard tag.name == "meta", let name = tag["name"] else { return false }
        return colourSchemeNames.contains(name.trimmingCharacters(in: .whitespaces).lowercased())
    }

    /// White, or close enough that a darkened email can drop it. A colour with alpha is taken as
    /// it shows on the light page, `content` in light, which is white.
    public static func isNearWhite(_ colour: RGBA, limits: NearWhiteLimits = .standard) -> Bool {
        let seen = colour.flattened(onto: lightPage)
        return ColourMath.relativeLuminance(of: seen) >= limits.luminance && ColourMath.oklab(of: seen).chroma < limits.chroma
    }

    private static let lightPage = PaletteColour.content.light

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
        namesColourSchemes(tag) && includesDark(tag["content"] ?? "")
    }

    /// The same in CSS, in a style attribute or a style sheet.
    private static func isDarkColourScheme(_ declaration: CSS.Declaration) -> Bool {
        colourSchemeNames.contains(declaration.property) && includesDark(declaration.value)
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

/// What one element or one style rule paints behind itself. As in CSS, an important declaration
/// wins, then a later one; the `background` shorthand sets both the colour and the image, and one
/// holding a string is dropped, as the browser drops it; a style wins over the `bgcolor` and
/// `background` attributes. Darkening reads it too (`BodyDarkening`).
nonisolated struct Painted {
    var image: Bool?
    var colour: RGBA?
    var setsColour = false

    init(_ declarations: [CSS.Declaration]) {
        for declaration in declarations.filter({ !$0.important }) + declarations.filter(\.important) {
            switch declaration.property {
            case "background":
                let tokens = CSS.tokens(declaration.value)
                guard !tokens.contains(where: { $0.hasPrefix("\"") || $0.hasPrefix("'") }) else { continue }
                image = Self.isImage(declaration.value)
                colour = tokens.lazy.compactMap(Self.colour).first
                setsColour = true
            case "background-color":
                if let parsed = Self.colour(declaration.value) {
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

    /// `exactly` reads `bgcolor` as the browser does (`browserLegacyColour`), and only on the
    /// elements it paints it behind (`paintsBgcolor`), as darkening needs; the rule reads it as DM1
    /// did.
    init(_ tag: SanitisedHTML.Tag, style: [CSS.Declaration], exactly: Bool = false) {
        self.init(style)
        if image == nil { image = !(tag["background"] ?? "").trimmingCharacters(in: .whitespaces).isEmpty }
        if !setsColour, !exactly || Self.paintsBgcolor.contains(tag.name) {
            colour = tag["bgcolor"].flatMap(exactly ? Self.browserLegacyColour : Self.legacyColour)
        }
    }

    /// The elements WebKit paints `bgcolor` behind (probe, DM5 fix round 4). On any other, a
    /// `span`, a `b` or a `p`, it is an attribute that paints nothing.
    static let paintsBgcolor: Set<String> = ["body", "table", "thead", "tbody", "tfoot", "tr", "td", "th", "col", "colgroup", "marquee"]

    /// An image always counts; a colour counts unless it is white or near-white under `limits`.
    func reason(_ limits: NearWhiteLimits) -> OwnColoursReason? {
        if image == true { return .backgroundImage }
        if let colour, !BodyLookRule.isNearWhite(colour, limits: limits) { return .backgroundColour }
        return nil
    }

    /// Whether a background value may draw an image: it holds a `url()` or a gradient anywhere,
    /// inside an `image-set()` or `-webkit-image-set()` too, as DM1's rule reads it.
    static func isImage(_ value: String) -> Bool {
        let value = value.lowercased()
        return value.contains("url(") || value.contains("gradient(")
    }

    /// A colour as a body's CSS gives one. `light-dark()` draws its first colour on a page with no
    /// dark colour scheme, as both pages a darkened email is read for are (probe, DM5 fix round 1).
    static func colour(_ text: String) -> RGBA? {
        let value = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard value.lowercased().hasPrefix("light-dark("), value.hasSuffix(")") else { return RGBA(css: value) }
        let arguments = CSS.split(String(value.dropFirst("light-dark(".count).dropLast()), at: [","])
        return arguments.count == 2 ? RGBA(css: arguments[0]) : nil
    }

    /// `bgcolor` as browsers still read it, with or without the hash.
    static func legacyColour(_ value: String) -> RGBA? {
        let value = value.trimmingCharacters(in: .whitespaces)
        return RGBA(css: value) ?? RGBA(hexDigits: Substring(value)).flatMap { [3, 6].contains(value.count) ? $0 : nil }
    }

    /// `bgcolor`, `color` or `text` exactly as the browser reads it (HTML, "rules for parsing a
    /// legacy colour value"): a named colour, `#` and three hex digits, or else any text made
    /// into three hex components, whitespace alone black; nil for nothing or `transparent` (DM5
    /// fix round 2). Names in ASCII case and hex digits in ASCII alone (round 3): the Kelvin sign
    /// is no "k" and a fullwidth digit no digit.
    static func browserLegacyColour(_ value: String) -> RGBA? {
        guard !value.isEmpty else { return nil }
        let whitespace: Set<Unicode.Scalar> = [" ", "\t", "\n", "\u{0C}", "\r"]
        var input = Array(value.unicodeScalars.drop { whitespace.contains($0) })
        while let last = input.last, whitespace.contains(last) { input.removeLast() }
        let text = String(String.UnicodeScalarView(input.map { ("A"..."Z").contains($0) ? Unicode.Scalar($0.value + 32)! : $0 }))
        if text == "transparent" { return nil }
        if input.allSatisfy(\.isASCII), let packed = CSSColourNames.values[text], !["canvas", "canvastext", "window", "windowtext"].contains(text) {
            return RGBA(packed: packed)
        }
        if input.count == 4, input[0] == "#", input.dropFirst().allSatisfy(\.properties.isASCIIHexDigit),
            let colour = RGBA(hexDigits: Substring(text.dropFirst())) {
            return colour
        }
        input = input.flatMap { $0.value > 0xFFFF ? ["0", "0"] : [$0] }
        if input.count > 128 { input = Array(input.prefix(128)) }
        if input.first == "#" { input.removeFirst() }
        input = input.map { $0.properties.isASCIIHexDigit ? $0 : "0" }
        while input.isEmpty || input.count % 3 != 0 { input.append("0") }
        let length = input.count / 3
        var components = (0..<3).map { Array(input[($0 * length)..<(($0 + 1) * length)]) }
        if length > 8 { components = components.map { Array($0.suffix(8)) } }
        while components[0].count > 2, components.allSatisfy({ $0.first == "0" }) { components = components.map { Array($0.dropFirst()) } }
        components = components.map { Array($0.prefix(2)) }
        let channels = components.map { UInt32(String(String.UnicodeScalarView($0)), radix: 16) ?? 0 }
        return RGBA(packed: channels[0] << 16 | channels[1] << 8 | channels[2])
    }
}
