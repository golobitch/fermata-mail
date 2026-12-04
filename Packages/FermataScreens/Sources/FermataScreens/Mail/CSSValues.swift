import Foundation

/// Whether the browser keeps a declaration darkening reads a colour or a background from, judged by
/// its value alone (CSS Color 4, CSS Backgrounds 3; DM5 fix round 2, N3). The browser drops a
/// declaration whose value doesn't parse, and the one before it applies; darkening has to know
/// which. Where this can't be sure, as for `var()`, a colour function it doesn't read, a value the
/// hashless colour quirk of a document with no doctype might read, or an escape, it says so, and
/// darkening leaves the email in its own colours.
///
/// A value is read as CSS reads it, by code point and ASCII (DM5 fix round 3): CR LF, CR and FF
/// are LF, whitespace is space, tab and LF alone, case is ASCII case, and a hex digit an ASCII one.
/// Every name CSS gives a value is ASCII, so a value holding anything else is one this can't be
/// sure of.
nonisolated enum CSSValidity: Equatable {
    case valid
    case invalid
    case unknown
}

nonisolated enum CSSValues {
    /// The properties darkening reads colours and backgrounds from.
    static let checked: Set<String> = ["color", "-webkit-text-fill-color", "background-color", "background", "background-image"]

    /// Whether the browser keeps `declaration`; valid for a property that colours neither text nor
    /// a background. Unknown, whatever its value, for one that does and that darkening doesn't
    /// read (`isUnmodelled`), so darkening leaves the email in its own colours.
    static func validity(of declaration: CSS.Declaration) -> CSSValidity {
        if isUnmodelled(declaration.property) { return .unknown }
        if let shown = showing(declaration) { return shown }
        guard checked.contains(declaration.property) else { return .valid }
        guard let value = ascii(declaration.value) else { return .unknown }
        if declaration.hasEscape || ["var(", "env(", "attr("].contains(where: value.contains) { return .unknown }
        // A background in the text's colour, which darkening changes, isn't followed.
        if declaration.property.hasPrefix("background"), value.contains("currentcolor") { return .unknown }
        let parts = components(value)
        guard let parts else { return .unknown }
        if parts.count == 1, wide.contains(parts[0]) { return keyword(parts[0], in: declaration.property) }
        if parts.isEmpty || parts.contains(where: wide.contains) { return .invalid }
        switch declaration.property {
        case "background": return background(parts)
        case "background-image": return images(parts)
        default: return parts.count == 1 ? colour(parts[0]) : .invalid
        }
    }

    /// Whether WebKit may decide through `property` the colour of text, or what a box paints
    /// behind it, in a way darkening doesn't read (DM5 fix round 4, ruling A; probe): `all`, which
    /// resets the colour and the background with the rest; a stroke round the text, a shadow, a
    /// background clipped to the text, a filter or a blend, which change what is drawn; a form
    /// control's own look; a mask, a reflection, or a border image, which paints over the middle
    /// of the box too. Matched by name alone, in ASCII lower case as CSS reads a property.
    /// Darkening reads `color`, the text fill colour, and the background (`checked`); a decoration's
    /// line, an outline, a border, a caret and SVG's paint colour neither text nor a box's
    /// background. Opacity, display and visibility are judged by their value (`showing`).
    static func isUnmodelled(_ property: String) -> Bool {
        unmodelled.contains(property) || unmodelledPrefixes.contains { property.utf8.starts(with: $0.utf8) }
    }

    private static let unmodelled: Set<String> = [
        "all", "-webkit-text-stroke", "-webkit-text-stroke-color", "stroke-color", "text-shadow", "box-shadow", "-webkit-box-shadow",
        "background-clip", "-webkit-background-clip", "background-blend-mode", "mix-blend-mode", "-webkit-mix-blend-mode",
        "filter", "-webkit-filter", "backdrop-filter", "-webkit-backdrop-filter", "-apple-color-filter", "appearance",
        "-webkit-appearance", "-webkit-box-reflect",
    ]

    /// Every property of a mask or a border image, whatever follows: `mask-image`, `-webkit-mask`,
    /// `mask-border-source`, `border-image-slice`, `-webkit-border-image` and the rest.
    private static let unmodelledPrefixes = ["mask", "-webkit-mask", "border-image", "-webkit-border-image"]

    /// For the properties that decide by their value whether text the walk darkens shows on the
    /// background its box paints (DM5 fix round 5, ruling A2; probe): nil for any other. Valid
    /// where it does, or where no text shows; unknown where text may show with no background under
    /// it, or where the walk can't read the value.
    /// - `display`: `contents` lays the element out as its children alone, with no box to paint a
    ///   background, so a highlight's text sits on the page. Any other value paints it or hides all.
    /// - `visibility`: `hidden` and `collapse` paint neither the background nor the text; `inherit`
    ///   and `unset` take the parent's. `visible`, and what comes to it (`initial`, `revert`,
    ///   `revert-layer`), shows a child's text again inside a hidden highlight.
    /// - `opacity`: none at all draws nothing, and full changes nothing, as preheaders are written;
    ///   anything between mixes the text and its background with the page.
    private static func showing(_ declaration: CSS.Declaration) -> CSSValidity? {
        let property = declaration.property
        guard ["display", "visibility", "opacity", "-webkit-opacity"].contains(property) else { return nil }
        guard !declaration.hasEscape, let value = ascii(declaration.value), let parts = components(value),
            !parts.contains(where: { $0.contains("(") })
        else { return .unknown }
        switch property {
        case "display":
            return parts.contains("contents") ? .unknown : .valid
        case "visibility":
            return parts.count == 1 && ["hidden", "collapse", "inherit", "unset"].contains(parts[0]) ? .valid : .unknown
        default:
            guard parts.count == 1 else { return .unknown }
            let part = parts[0]
            if wide.contains(part) { return .valid }
            let number = /[+-]?(?:[0-9]+(?:\.[0-9]+)?|\.[0-9]+)(?:e[+-]?[0-9]+)?/
            let percentage = part.hasSuffix("%")
            let digits = percentage ? String(part.dropLast()) : part
            guard digits.wholeMatch(of: number) != nil, let amount = Double(digits) else { return .unknown }
            let whole = percentage ? 100.0 : 1.0
            return amount <= 0 || amount >= whole ? .valid : .unknown
        }
    }

    /// How an element lays out, as far as whether its text sits on a highlight that an element
    /// round it paints (final review, I1).
    enum Layout: Equatable {
        /// A run of text in the line it is in, or nothing at all: what lies under it is what lies
        /// under the line.
        case inline
        /// A block, whose background, if it paints one, lies under everything inside it.
        case block
        /// Either, or something else again.
        case unsure
    }

    /// The layout the declarations CSS applies give an element, of those `declarations` the
    /// browser keeps, by `display`, `float` and `position` (final review, I1). `inline` or `none`,
    /// with no float and a `position` that keeps it in the line (`static`, `relative`, `sticky`),
    /// is inline. `block`, `inline-block`, `list-item` or `flow-root`, a float to either side, or a
    /// position that takes it out of the line (`absolute`, `fixed`), which makes a block of it, is
    /// a block. Any other value, or one it can't read, is unsure. Nil where none of the three is
    /// set, so the element lays out as its name says.
    static func layout(_ declarations: [CSS.Declaration]) -> Layout? {
        func value(_ property: String) -> [String]?? {
            guard let declaration = CSS.winning(property, in: declarations) else { return nil }
            guard !declaration.hasEscape, let value = ascii(declaration.value) else { return .some(nil) }
            return .some(components(value))
        }
        let display = value("display"), float = value("float"), position = value("position")
        if display == nil, float == nil, position == nil { return nil }
        let blocks: Set<[String]> = [["block"], ["inline-block"], ["list-item"], ["flow-root"]]
        var layout = Layout.inline
        switch display {
        case nil, .some(.some(["inline"])): break
        case .some(.some(["none"])): return .inline
        case .some(.some(let parts)) where blocks.contains(parts): layout = .block
        default: return .unsure
        }
        switch float {
        case nil, .some(.some(["none"])): break
        case .some(.some(["left"])), .some(.some(["right"])): layout = .block
        default: return .unsure
        }
        switch position {
        case nil, .some(.some(["static"])), .some(.some(["relative"])), .some(.some(["sticky"])): break
        case .some(.some(["absolute"])), .some(.some(["fixed"])): layout = .block
        default: return .unsure
        }
        return layout
    }

    /// Whether `text` is a colour the browser keeps, in a property that takes one.
    static func colour(_ text: String) -> CSSValidity {
        guard let text = ascii(text) else { return .unknown }
        if text.hasPrefix("#") {
            let digits = text.unicodeScalars.dropFirst()
            return [3, 4, 6, 8].contains(digits.count) && digits.allSatisfy(isHexDigit) ? .valid : .invalid
        }
        if let open = text.firstIndex(of: "(") {
            guard text.hasSuffix(")") else { return .unknown }
            let name = String(text[..<open])
            let inside = String(text[text.index(after: open)..<text.index(before: text.endIndex)])
            switch name {
            case "rgb", "rgba", "hsl", "hsla":
                return isStrict(name, inside) && RGBA(css: text) != nil ? .valid : .unknown
            case "light-dark":
                let arguments = CSS.split(inside, at: [","]).map(trimmed)
                guard arguments.count == 2 else { return .invalid }
                let both = arguments.map(colour)
                if both.allSatisfy({ $0 == .valid }) { return .valid }
                return both.contains(.unknown) ? .unknown : .invalid
            default:
                // hwb(), lab(), oklch(), color(), color-mix() and the like, which this doesn't read.
                return .unknown
            }
        }
        if text.hasPrefix("\"") || text.hasPrefix("'") { return .invalid }
        if ["currentcolor", "transparent"].contains(text) || CSSColourNames.values[text] != nil { return .valid }
        if text.hasPrefix("-") || systemColours.contains(text) { return .unknown }
        // The hashless colour quirk reads a number, or a name of hex digits, as a hex colour.
        if let first = text.unicodeScalars.first, ("0"..."9").contains(first) || first == "." || first == "+" { return .unknown }
        if !text.isEmpty, text.unicodeScalars.allSatisfy(isHexDigit) { return .unknown }
        return .invalid
    }

    /// The CSS-wide keywords, which every property takes alone.
    private static let wide: Set<String> = ["inherit", "initial", "unset", "revert", "revert-layer"]

    /// A CSS-wide keyword alone, as `property`'s value: valid where darkening reads what it comes
    /// to as the browser does (DM5 fix round 3). `revert` and `revert-layer` go back to WebKit's own
    /// style sheet, a link's blue among it. `inherit`, `initial` and `unset` are followed for the
    /// colour and the text fill colour (`initial` is black and currentColor, the others inherit),
    /// and `initial` and `unset` for the shorthand and the image (no colour and no image). On
    /// `background-color` they would hide a `bgcolor` or a rule's background, or repeat the
    /// parent's, and on the shorthand and the image `inherit` repeats the parent's: none of which
    /// darkening follows.
    private static func keyword(_ keyword: String, in property: String) -> CSSValidity {
        switch keyword {
        case "inherit", "initial", "unset":
            if ["color", "-webkit-text-fill-color"].contains(property) { return .valid }
            return property == "background-color" || keyword == "inherit" ? .unknown : .valid
        default:
            return .unknown
        }
    }

    /// System colours, as CSS Color 4 and its deprecated list name them, beyond the four
    /// `CSSColourNames` reads.
    private static let systemColours: Set<String> = [
        "accentcolor", "accentcolortext", "activetext", "buttonborder", "buttonface", "buttontext", "field", "fieldtext",
        "graytext", "highlight", "highlighttext", "linktext", "mark", "marktext", "selecteditem", "selecteditemtext",
        "visitedtext", "activeborder", "activecaption", "appworkspace", "background", "buttonhighlight", "buttonshadow",
        "captiontext", "inactiveborder", "inactivecaption", "inactivecaptiontext", "infobackground", "infotext", "menu",
        "menutext", "scrollbar", "threeddarkshadow", "threedface", "threedhighlight", "threedlightshadow", "threedshadow",
        "windowframe", "text", "webkit-link",
    ]

    /// `background-image`: a list of images, `none` among them.
    private static func images(_ parts: [String]) -> CSSValidity {
        var verdict = CSSValidity.valid
        for layer in layers(parts) {
            guard layer.count == 1 else { return .invalid }
            switch image(layer[0]) {
            case .valid?: break
            case .unknown?: verdict = .unknown
            case .invalid?, nil: return .invalid
            }
        }
        return verdict
    }

    /// The `background` shorthand, layer by layer: at most one image, one repeat, one attachment,
    /// one position with a size after "/", and two boxes, each kind's parts together; a colour only
    /// in the last layer. A part that is none of these makes the declaration invalid; a position of
    /// three or four parts, or one this can't read, unknown.
    private static func background(_ parts: [String]) -> CSSValidity {
        let layers = layers(parts)
        var verdict = CSSValidity.valid
        for (index, layer) in layers.enumerated() {
            guard !layer.isEmpty else { return .invalid }
            var kinds: [Kind] = []
            var positions: [String] = []
            var at = 0
            while at < layer.count {
                let part = layer[at]
                at += 1
                let kind: Kind
                if part == "/" {
                    // A size, straight after a position: cover or contain, or one or two lengths
                    // or auto.
                    guard kinds.last == .position, at < layer.count else { return .invalid }
                    if ["cover", "contain"].contains(layer[at]) {
                        at += 1
                    } else {
                        var sizes = 0
                        while sizes < 2, at < layer.count, layer[at] == "auto" || isLength(layer[at]) {
                            sizes += 1
                            at += 1
                        }
                        guard sizes > 0 else { return isLengthLike(layer[at]) ? .unknown : .invalid }
                    }
                    kind = .size
                } else if ["text", "-webkit-text", "border-area"].contains(part) {
                    // A background clipped to the text, or to the border's area, which darkening
                    // doesn't read (round 4).
                    return .unknown
                } else if let validity = image(part) {
                    guard validity != .invalid else { return .invalid }
                    if validity == .unknown { verdict = .unknown }
                    kind = .image
                } else if ["repeat-x", "repeat-y"].contains(part) {
                    kind = .repeatAxis
                } else if ["repeat", "no-repeat", "space", "round"].contains(part) {
                    kind = .repeating
                } else if ["scroll", "fixed", "local"].contains(part) {
                    kind = .attachment
                } else if ["border-box", "padding-box", "content-box"].contains(part) {
                    kind = .box
                } else if ["top", "bottom", "left", "right", "center"].contains(part) || isLength(part) {
                    positions.append(part)
                    kind = .position
                } else if isLengthLike(part) {
                    // A unitless number, which the quirk for lengths may read, or a unit this
                    // doesn't know.
                    return .unknown
                } else {
                    switch colour(part) {
                    case .valid: break
                    case .unknown: verdict = .unknown
                    case .invalid: return .invalid
                    }
                    kind = .colour
                }
                kinds.append(kind)
            }
            // Each kind's parts are together, and come as often as the grammar lets them.
            var runs: [(kind: Kind, count: Int)] = []
            for kind in kinds {
                if runs.last?.kind == kind { runs[runs.count - 1].count += 1 } else { runs.append((kind, 1)) }
            }
            let count = { (kind: Kind) in runs.filter { $0.kind == kind }.count }
            let longest = { (kind: Kind) in runs.filter { $0.kind == kind }.map(\.count).max() ?? 0 }
            for kind in [Kind.image, .attachment, .size] where count(kind) > 1 || longest(kind) > 1 { return .invalid }
            if count(.colour) > (index == layers.count - 1 ? 1 : 0) || longest(.colour) > 1 { return .invalid }
            if kinds.filter({ $0 == .box }).count > 2 { return .invalid }
            if count(.repeating) > 1 || longest(.repeating) > 2 || count(.repeatAxis) > 1 || longest(.repeatAxis) > 1
                || (count(.repeating) > 0 && count(.repeatAxis) > 0) {
                return .invalid
            }
            if count(.position) > 1 { return .invalid }
            switch positions.count {
            case 0, 1: break
            case 2: if !isPosition(positions[0], positions[1]) { return .unknown }
            default: return .unknown
            }
        }
        return verdict
    }

    private enum Kind {
        case image, repeating, repeatAxis, attachment, box, position, size, colour
    }

    /// Whether two parts make a position: a horizontal and a vertical, or two keywords either way.
    private static func isPosition(_ first: String, _ second: String) -> Bool {
        let horizontal: Set<String> = ["left", "right", "center"]
        let vertical: Set<String> = ["top", "bottom", "center"]
        if (horizontal.contains(first) || isLength(first)) && (vertical.contains(second) || isLength(second)) { return true }
        return vertical.contains(first) && horizontal.contains(second)
    }

    /// An image or `none`; nil for a part that is no image.
    private static func image(_ part: String) -> CSSValidity? {
        if part == "none" { return .valid }
        if part.hasPrefix("url("), part.hasSuffix(")") {
            let inside = trimmed(String(part.dropFirst(4).dropLast())).unicodeScalars
            if let quote = inside.first, quote == "\"" || quote == "'" {
                return inside.count >= 2 && inside.last == quote && !inside.dropFirst().dropLast().contains(quote) ? .valid : .unknown
            }
            // An unquoted URL ends at whitespace, and a quote, a bracket or a character that
            // doesn't print makes it a bad one.
            return inside.contains(where: { whitespace.contains($0) || "\"'(".unicodeScalars.contains($0) || !isPrintable($0) })
                ? .unknown : .valid
        }
        guard let open = part.firstIndex(of: "(") else { return nil }
        let name = part[..<open]
        return name.hasSuffix("gradient") || name.hasSuffix("image-set") || name.hasSuffix("cross-fade") || ["image", "element", "paint"].contains(name)
            ? .unknown : nil
    }

    /// Zero, or a number with a length unit or "%".
    private static func isLength(_ part: String) -> Bool {
        if part.wholeMatch(of: /[+-]?(?:[0-9]+(?:\.[0-9]+)?|\.[0-9]+)(?:e[+-]?[0-9]+)?(px|em|rem|ex|ch|vw|vh|vmin|vmax|cm|mm|q|in|pt|pc|%)/) != nil {
            return true
        }
        return part.wholeMatch(of: /[+-]?0+(?:\.0+)?/) != nil
    }

    /// A number, with or without a unit.
    private static func isLengthLike(_ part: String) -> Bool {
        part.wholeMatch(of: /[+-]?(?:[0-9]+(?:\.[0-9]+)?|\.[0-9]+)(?:e[+-]?[0-9]+)?[a-z%]*/) != nil || part.hasPrefix("calc(")
            || part.hasPrefix("min(") || part.hasPrefix("max(") || part.hasPrefix("clamp(")
    }

    /// The parts split at the commas between layers.
    private static func layers(_ parts: [String]) -> [[String]] {
        parts.split(separator: ",", omittingEmptySubsequences: false).map(Array.init)
    }

    /// The value's parts at the top level: split at whitespace, with "," and "/" as parts of their
    /// own; brackets and strings kept whole. Nil if a bracket or a string is left open.
    static func components(_ value: String) -> [String]? {
        var parts: [String] = []
        var current = ""
        var depth = 0
        var quote: Unicode.Scalar?
        func end() {
            if !current.isEmpty { parts.append(current) }
            current = ""
        }
        for character in value.unicodeScalars {
            if let open = quote {
                current.unicodeScalars.append(character)
                if character == open { quote = nil }
                continue
            }
            switch character {
            case "\"", "'":
                quote = character
                current.unicodeScalars.append(character)
            case "(":
                depth += 1
                current.unicodeScalars.append(character)
            case ")":
                depth -= 1
                guard depth >= 0 else { return nil }
                current.unicodeScalars.append(character)
            case _ where depth > 0:
                current.unicodeScalars.append(character)
            case _ where whitespace.contains(character):
                end()
            case ",", "/":
                end()
                parts.append(String(Character(character)))
            default:
                current.unicodeScalars.append(character)
            }
        }
        guard depth == 0, quote == nil else { return nil }
        end()
        return parts
    }

    /// Whether a `rgb()` or `hsl()` is written as CSS Color 4 allows: the legacy form with commas,
    /// its numbers all numbers or all percentages; or the modern one with spaces and "/" before
    /// the alpha.
    private static func isStrict(_ name: String, _ inside: String) -> Bool {
        let number = /[+-]?(?:[0-9]+(?:\.[0-9]+)?|\.[0-9]+)(?:e[+-]?[0-9]+)?/
        func isNumber(_ text: String) -> Bool { text.wholeMatch(of: number) != nil }
        func isPercentage(_ text: String) -> Bool { text.hasSuffix("%") && isNumber(String(text.dropLast())) }
        func isHue(_ text: String) -> Bool {
            isNumber(text) || ["deg", "grad", "rad", "turn"].contains { text.hasSuffix($0) && isNumber(String(text.dropLast($0.count))) }
        }
        let isRGB = name.hasPrefix("rgb")
        if inside.contains(",") {
            let parts = inside.split(separator: ",", omittingEmptySubsequences: false).map { trimmed(String($0)) }
            guard parts.count == 3 || parts.count == 4 else { return false }
            if parts.count == 4, !(isNumber(parts[3]) || isPercentage(parts[3])) { return false }
            if isRGB {
                return parts.prefix(3).allSatisfy(isNumber) || parts.prefix(3).allSatisfy(isPercentage)
            }
            return isHue(parts[0]) && isPercentage(parts[1]) && isPercentage(parts[2])
        }
        guard let parts = components(inside) else { return false }
        let channels = parts.prefix { $0 != "/" }
        guard channels.count == 3 else { return false }
        if parts.count > 3 {
            guard parts.count == 5, parts[3] == "/", isNumber(parts[4]) || isPercentage(parts[4]) else { return false }
        }
        if isRGB { return channels.allSatisfy { isNumber($0) || isPercentage($0) } }
        return isHue(channels[0]) && channels.dropFirst().allSatisfy { isNumber($0) || isPercentage($0) }
    }

    // MARK: ASCII, as CSS reads it

    /// CSS's whitespace, once CR LF, CR and FF are read as LF.
    private static let whitespace: Set<Unicode.Scalar> = [" ", "\t", "\n"]

    /// `text` as CSS reads it: CR LF, CR and FF as LF, ASCII letters lower-cased and nothing else;
    /// nil if it holds a character outside ASCII, or NUL, which CSS reads as U+FFFD.
    private static func ascii(_ text: String) -> String? {
        var result = String.UnicodeScalarView()
        var afterCR = false
        for scalar in text.unicodeScalars {
            guard scalar.isASCII, scalar != "\0" else { return nil }
            if scalar == "\n", afterCR {
                afterCR = false
                continue
            }
            afterCR = scalar == "\r"
            switch scalar {
            case "\r", "\u{0C}": result.append("\n")
            case "A"..."Z": result.append(Unicode.Scalar(scalar.value + 32)!)
            default: result.append(scalar)
            }
        }
        return String(result)
    }

    private static func isHexDigit(_ scalar: Unicode.Scalar) -> Bool {
        ("0"..."9").contains(scalar) || ("a"..."f").contains(scalar) || ("A"..."F").contains(scalar)
    }

    /// Not a control character: what CSS calls a non-printable code point makes a URL a bad one.
    private static func isPrintable(_ scalar: Unicode.Scalar) -> Bool {
        !((0x00...0x08).contains(scalar.value) || scalar.value == 0x0B || (0x0E...0x1F).contains(scalar.value) || scalar.value == 0x7F)
    }

    /// Without CSS's whitespace at either end.
    private static func trimmed(_ text: String) -> String {
        var scalars = text.unicodeScalars[...]
        while let first = scalars.first, whitespace.contains(first) { scalars = scalars.dropFirst() }
        while let last = scalars.last, whitespace.contains(last) { scalars = scalars.dropLast() }
        return String(String.UnicodeScalarView(scalars))
    }
}
