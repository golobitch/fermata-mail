import Foundation
import Testing
@testable import FermataScreens

/// Dark mode, DM5 (spec section 13, "Message bodies"): the rewrite that darkens an email that sets
/// no colours of its own, one test for each of the section's points (plan, call 6), and the check
/// that a darkened email leaves no text under 4.5:1 (RF-DM-4).
struct BodyDarkeningTests {
    let page = PaletteColour.content.dark
    let text = PaletteColour.text.dark

    @Test func sitsOnContentWithTextColour() {
        #expect(BodyDarkening.styleSheet.contains("html{background-color:\(page.cssHex);color:\(text.cssHex)}"))
        let document = BodyPolicy.document(for: "<p>Hello</p>", drawn: .darkened)
        #expect(document.contains(BodyDarkening.styleSheet + "<style>.fermata-placeholder{"))
        #expect(document.hasSuffix("<p>Hello</p>"))
        // A body that sets white has it taken away, so the page shows.
        #expect(BodyDarkening.darkened(##"<body bgcolor="#FFFFFF" style="background:white">Hi</body>"##) == "<body>Hi</body>")
    }

    @Test(arguments: ["#000", "black", "windowtext", "#222222", "#333333", "#444444", "#1F1F1F", "rgb(0, 0, 0)", "rgba(0,0,0,0.87)", "initial"])
    func defaultBlackAndGreysBecomeText(_ colour: String) {
        #expect(BodyDarkening.darkened(#"<div style="color:\#(colour)">a</div>"#) == #"<div style="color:\#(text.cssHex)">a</div>"#)
        if RGBA(css: colour) != nil, !colour.hasPrefix("rgb") {
            #expect(BodyDarkening.darkened(#"<font color="\#(colour)">a</font>"#) == #"<font color="\#(text.cssHex)">a</font>"#)
        }
    }

    /// Gmail's grey signature, Outlook's link and visited colours, a red and a green: each keeps its
    /// hue and is lightened only until it reads at 4.5:1 on the page.
    @Test(arguments: ["#CC0000", "#1155CC", "#0B6623", "#5F6368", "rgb(96,96,96)", "#467886", "#96607D", "#7A1410"])
    func otherColoursKeepHueAndReachFourAndAHalf(_ written: String) throws {
        let original = try #require(RGBA(css: written))
        let darkened = BodyDarkening.darkened(#"<span style="color:\#(written)">a</span>"#)
        let shown = try #require(Self.colours(in: darkened).first)
        let ratio = ColourMath.contrast(shown, page)
        #expect(ratio >= 4.5)
        #expect(ratio < 4.75, "lightened no further than it takes: \(ratio)")
        let (before, after) = (ColourMath.oklab(of: original), ColourMath.oklab(of: shown))
        #expect(after.lightness > before.lightness)
        if before.chroma > 0.03 {
            let turn = abs(after.hue - before.hue).truncatingRemainder(dividingBy: 360)
            #expect(min(turn, 360 - turn) < 3, "hue \(before.hue) became \(after.hue)")
        }
    }

    @Test func colourThatReadsAlreadyIsKept() {
        for html in [#"<span style="color:#FF8A80">a</span>"#, ##"<font color="#9DDCB4">a</font>"##, #"<div style="color:rgb(136,136,136)">a</div>"#] {
            #expect(BodyDarkening.darkened(html) == html)
        }
    }

    @Test func linksAreAccentTextUnlessColoured() throws {
        #expect(BodyDarkening.styleSheet.contains("a{color:\(PaletteColour.accentText.dark.cssHex)}"))
        let plain = #"<a href="https://example.test/agenda">the agenda</a>"#
        #expect(BodyDarkening.darkened(plain) == plain)

        let coloured = BodyDarkening.darkened(try BodyFixtures.stored("coloured-link"))
        let link = try #require(coloured.firstMatch(of: /<a href="https:\/\/example.test\/agenda" style="color:(#[0-9A-F]{6})">/))
        let shown = try #require(RGBA(css: String(link.1)))
        let sent = try #require(RGBA(css: "#1155CC"))
        #expect(ColourMath.contrast(shown, page) >= 4.5)
        #expect(abs(ColourMath.oklab(of: shown).hue - ColourMath.oklab(of: sent).hue) < 3)
    }

    /// The fixture's yellow, its named yellow, Gmail's pale orange and a mark: each keeps its
    /// background, and its text is the light appearance's dark `text`, which reads on all four.
    @Test func highlightKeepsItsBackgroundAndDarkText() throws {
        let darkened = BodyDarkening.darkened(try BodyFixtures.stored("highlight"))
        let dark = "color:\(PaletteColour.text.light.cssHex) !important"
        #expect(darkened.contains(#"<span style="background-color:rgb(255,255,0);\#(dark)">Friday 11 December</span>"#))
        #expect(darkened.contains(#"<span style="background:yellow;\#(dark)">budget stays as it is</span>"#))
        #expect(darkened.contains(#"<b style="background-color:#FCE8B2;\#(dark)">bring the signed form</b>"#))
        #expect(darkened.contains(#"<mark style="\#(dark)">the room key</mark>"#))

        // A link on a highlight takes the highlight's text, rather than accentText on yellow.
        let link = BodyDarkening.darkened(#"<span style="background:yellow">See <a href="https://example.test/">the plan</a></span>"#)
        #expect(link == #"<span style="background:yellow;\#(dark)">See <a href="https://example.test/" style="color:inherit !important">the plan</a></span>"#)
    }

    @Test func imagesAreUntouched() {
        let html = #"""
            <p style="color:#000"><img src="https://images.example.test/a.png" width="120" height="40" alt="Logo" style="background:#FFFFFF;color:#000"> \#
            <span style="background-image:url(&quot;https://images.example.test/dots.png&quot;);color:#000">dots</span> \#
            <span style="background:#FFFFFF url(https://images.example.test/paper.png) repeat">paper</span> \#
            <img src="data:image/png;base64,iVBORw0KGgo=" width="10" height="10"></p>\#
            <style>.badge{background:#FFFFFF url(https://images.example.test/b.png);color:#000}</style>
            """#
        let darkened = BodyDarkening.darkened(html)
        #expect(darkened != html, "the text around the images was darkened")
        let images = { (html: String) in html.matches(of: /<img\b[^>]*>/).map { String($0.0) } }
        #expect(images(darkened) == images(html))
        let backgrounds = { (html: String) in html.matches(of: /background(?:-image)?:[^;"}]*url\([^)]*\)[^;"}]*/).map { String($0.0) } }
        #expect(backgrounds(darkened).count == 3)
        #expect(backgrounds(darkened) == backgrounds(html))
    }

    @Test func whiteBlockBackgroundsAreDropped() throws {
        let html = #"""
            <table bgcolor="#FFFFFF"><tr><td bgcolor="#FAFAFA" style="padding:4px">a</td>\#
            <td bgcolor="#1B2A4A" style="background-color:#FFFFFF">b</td></tr></table>\#
            <div style="background-color:#FFFFFF;padding:8px">c</div><div style="background:white">d</div>\#
            <span style="background-color: rgb(255, 255, 255);">e</span>\#
            <style>body{background-color:#FFFFFF;margin:0}</style>
            """#
        #expect(BodyDarkening.darkened(html) == #"""
            <table><tr><td style="padding:4px">a</td><td>b</td></tr></table>\#
            <div style="padding:8px">c</div><div>d</div><span>e</span>\#
            <style>body{margin:0}</style>
            """#)
    }

    /// A sender's style sheet is darkened rule by rule, in place: its comments, at-rules and spacing
    /// stay. A rule that keeps a background and sets no colour gets one that reads on it.
    @Test func styleSheetRulesAreRewrittenInPlace() throws {
        let link = BodyDarkening.readable(try #require(RGBA(css: "#1155CC")), on: page).cssHex
        let tag = BodyDarkening.readable(PaletteColour.text.light, on: try #require(RGBA(css: "#FFF59D"))).cssHex
        #expect(BodyDarkening.darkened("""
            <style>/* brand */ p.note{color:#000; margin:0} @media (max-width:600px){ .card{background:#FFFFFF;padding:4px} } \
            @font-face{font-family:Brand} a:link{color:#1155CC !important} span.tag{background:#FFF59D}</style><p class="note">Hi</p>
            """) == """
            <style>/* brand */ p.note{color:\(text.cssHex); margin:0} @media (max-width:600px){ .card{padding:4px} } \
            @font-face{font-family:Brand} a:link{color:\(link) !important} span.tag{background:#FFF59D;color:\(tag)}</style><p class="note">Hi</p>
            """)
    }

    /// RF-DM-4: in every darkened fixture, and in two hostile ones (dark text in a dark box on an
    /// inline element; near-white text on a near-white block, beside dark text), every run of text
    /// reads at 4.5:1 or more on what it sits on, whatever colour the document can give it.
    @Test func noTextUnderFourAndAHalfInADarkenedDocument() throws {
        let darkened = try BodyFixtures.allNames().filter { try BodyFixtures.look($0) == .darkened }
        #expect(Set(["hostile-dark-box", "hostile-near-white", "fixture-set-plain-email", "gmail-reply", "outlook-desktop"])
            .isSubset(of: darkened))
        for name in darkened {
            let check = TextContrastCheck(darkenedBody: BodyDarkening.darkened(try BodyFixtures.stored(name)))
            #expect(!check.runs.isEmpty, "\(name) has text")
            for run in check.runs where run.ratio < 4.5 {
                Issue.record("\(name): “\(run.text)” in \(run.colour.cssHex) on \(run.backdrop.cssHex), \(run.ratio)")
            }
            for rule in check.unreadableRules { Issue.record("\(name): \(rule)") }
        }
    }

    /// The checker finds what it is there to find: the same hostile fixtures, not darkened.
    @Test func checkFindsTextThatDoesNotRead() throws {
        for name in ["hostile-dark-box", "hostile-near-white", "gmail-reply"] {
            let check = TextContrastCheck(darkenedBody: try BodyFixtures.stored(name))
            #expect(check.runs.contains { $0.ratio < 4.5 }, "\(name)")
        }
    }

    @Test func securityPolicyIsUnchanged() throws {
        for name in try BodyFixtures.allNames() {
            let html = try BodyFixtures.stored(name)
            for remote in [RemoteContent.blocked, .allowed] {
                let policy = #"<meta http-equiv="Content-Security-Policy" content="\#(BodyPolicy.contentSecurityPolicy(remote))">"#
                #expect(BodyPolicy.document(for: html, drawn: .darkened, remote: remote).hasPrefix(policy), "\(name)")
            }
            // The rewrite brings in nothing that could load.
            let darkened = BodyDarkening.darkened(html)
            for loads in ["url(", "@import", "src=", "href="] {
                #expect(darkened.components(separatedBy: loads).count == html.components(separatedBy: loads).count, "\(name): \(loads)")
            }
        }
        let added = BodyPolicy.document(for: "", drawn: .darkened)
        for loads in ["url(", "@import", "@font-face", "image-set(", "src:", "src=", "href"] {
            #expect(!added.lowercased().contains(loads), "\(loads)")
        }
    }

    /// Every colour written in `html`'s style attributes and colour attributes, in order.
    static func colours(in html: String) -> [RGBA] {
        html.matches(of: /(?:color:|color=")(#[0-9A-Fa-f]{6})/).compactMap { RGBA(css: String($0.1)) }
    }
}

/// Every run of text in a darkened body, with each colour it may be drawn in and what it sits on,
/// worked out from the document alone (RF-DM-4), as WebKit would draw it beside `BodyDarkening`'s
/// style sheet:
/// - the page is `content`; text with no colour of its own is `text`, a link's `accentText`, a
///   mark's black on yellow;
/// - a colour comes from a style attribute, then from any rule of the sender's whose selector may
///   pick the element, then from a colour attribute, else it is inherited. Where a rule may pick it,
///   each colour such a rule sets is one the text may take, unless an inline colour wins;
/// - a background comes from the element's style or `bgcolor`, drawn over what lies beneath.
/// A rule that keeps a background must also set a colour that reads on it (`unreadableRules`).
struct TextContrastCheck {
    struct Run {
        let text: String
        let colour: RGBA
        let backdrop: RGBA
        var ratio: Double { ColourMath.contrast(colour, backdrop) }
    }

    private(set) var runs: [Run] = []
    private(set) var unreadableRules: [String] = []

    private struct Element {
        let name: String
        let classes: Set<String>
        let id: String?
        let colours: [RGBA]
        let backdrop: RGBA
    }

    private struct Rule {
        let selectors: [String]
        let colour: Value?
        let important: Bool
    }

    private enum Value: Equatable {
        case colour(RGBA)
        case inherit
    }

    private static let page = PaletteColour.content.dark
    private static let void: Set<String> = ["area", "base", "basefont", "br", "col", "embed", "hr", "img", "input", "link", "meta", "param", "source", "track", "wbr"]

    init(darkenedBody html: String) {
        var rules: [Rule] = []
        for sheet in html.matches(of: /<style\b[^>]*>([\s\S]*?)<\/style>/) {
            CSS.read(sheet: String(sheet.1)) { selectors, block in
                let declarations = Self.declarations(block)
                let colour = declarations.last { $0.property == "color" }
                rules.append(Rule(selectors: selectors.split(separator: ",").map { $0.trimmingCharacters(in: .whitespacesAndNewlines) },
                                  colour: colour.flatMap { Self.value($0.value) }, important: colour?.important ?? false))
                if let background = Self.background(declarations) {
                    let backdrop = background.flattened(onto: Self.page)
                    let shown = colour.flatMap { RGBA(css: $0.value) }
                    if shown.map({ ColourMath.contrast($0, backdrop) < 4.5 }) ?? true {
                        unreadableRules.append("\(selectors) { \(block) } paints \(backdrop.cssHex) with no colour that reads on it")
                    }
                }
            } condition: { _ in }
        }

        let body = html.replacing(/<style\b[^>]*>[\s\S]*?<\/style>/, with: "")
        let root = Element(name: "html", classes: [], id: nil, colours: [PaletteColour.text.dark], backdrop: Self.page)
        var open: [Element] = [root]
        var rest = body[...]
        while !rest.isEmpty {
            guard let tag = rest.firstMatch(of: /<(\/?)([a-zA-Z][\w:-]*)((?:\s+[^\s=>]+(?:="[^"]*")?)*)\s*>/) else {
                record(rest, in: open.last!)
                break
            }
            record(rest[..<tag.range.lowerBound], in: open.last!)
            rest = rest[tag.range.upperBound...]
            let name = tag.2.lowercased()
            if !tag.1.isEmpty {
                if let index = open.lastIndex(where: { $0.name == name }), index > 0 { open.removeSubrange(index...) }
                continue
            }
            let element = Self.element(name, attributes: Self.attributes(String(tag.3)), in: open, rules: rules)
            if !Self.void.contains(name) { open.append(element) }
        }
    }

    private mutating func record(_ text: Substring, in element: Element) {
        let visible = text.replacing("&nbsp;", with: " ").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !visible.isEmpty else { return }
        for colour in element.colours {
            runs.append(Run(text: String(visible.prefix(40)), colour: colour.flattened(onto: element.backdrop), backdrop: element.backdrop))
        }
    }

    private static func element(_ name: String, attributes: [String: String], in open: [Element], rules: [Rule]) -> Element {
        let parent = open.last!
        let style = declarations(attributes["style"] ?? "")
        let classes = Set((attributes["class"] ?? "").split(whereSeparator: \.isWhitespace).map(String.init))
        let id = attributes["id"]

        var backdrop = parent.backdrop
        if let background = background(style) ?? attributes["bgcolor"].flatMap({ RGBA(css: $0) ?? RGBA(css: "#" + $0) }) {
            backdrop = background.flattened(onto: parent.backdrop)
        } else if name == "mark" {
            backdrop = RGBA(css: "yellow")!.flattened(onto: parent.backdrop)
        }

        func resolved(_ value: Value) -> [RGBA] {
            switch value {
            case .colour(let colour): [colour]
            case .inherit: parent.colours
            }
        }
        let inline = style.last { $0.property == "color" }
        let ancestors = Array(open.dropFirst())
        let matching = rules.filter { rule in
            rule.colour != nil && rule.selectors.contains { selects($0, name: name, classes: classes, id: id, ancestors: ancestors) }
        }
        let attribute = ["font": "color", "basefont": "color", "body": "text"][name].flatMap { attributes[$0] }.flatMap { RGBA(css: $0) }
        var colours: [RGBA]
        if let inline, let value = value(inline.value) {
            colours = resolved(value) + matching.filter { $0.important && !inline.important }.flatMap { resolved($0.colour!) }
        } else if !matching.isEmpty {
            colours = matching.flatMap { resolved($0.colour!) } + (name == "a" ? [PaletteColour.accentText.dark] : [])
        } else if let attribute {
            colours = [attribute]
        } else if name == "a" {
            colours = [PaletteColour.accentText.dark]
        } else if name == "mark" {
            colours = [RGBA(css: "black")!]
        } else {
            colours = parent.colours
        }
        return Element(name: name, classes: classes, id: id, colours: colours, backdrop: backdrop)
    }

    /// Whether `selector` may pick the element, reading `>`, `+` and `~` as loosely as a space, and
    /// pseudo-classes and attribute tests as always true. One with a pseudo-element draws no text of
    /// the page's.
    private static func selects(_ selector: String, name: String, classes: Set<String>, id: String?, ancestors: [Element]) -> Bool {
        guard !selector.contains("::") else { return false }
        let compounds = selector.split(whereSeparator: { $0.isWhitespace || ">+~".contains($0) }).map(String.init)
        guard let last = compounds.last, matches(last, name: name, classes: classes, id: id) else { return false }
        var remaining = ancestors[...]
        for compound in compounds.dropLast().reversed() {
            guard let index = remaining.lastIndex(where: { matches(compound, name: $0.name, classes: $0.classes, id: $0.id) }) else { return false }
            remaining = remaining[..<index]
        }
        return true
    }

    private static func matches(_ compound: String, name: String, classes: Set<String>, id: String?) -> Bool {
        let simple = compound.replacing(/\[[^\]]*\]/, with: "").replacing(/:[\w-]+(\([^)]*\))?/, with: "")
        let type = simple.prefix { $0.isLetter || $0.isNumber || $0 == "-" || $0 == "*" }.lowercased()
        if !type.isEmpty, type != "*", type != name { return false }
        for part in simple.dropFirst(type.count).matches(of: /([.#])([\w-]+)/) {
            if part.1 == "." ? !classes.contains(String(part.2)) : id != String(part.2) { return false }
        }
        return true
    }

    private struct Declaration {
        let property: String
        let value: String
        let important: Bool
    }

    private static func declarations(_ text: String) -> [Declaration] {
        text.replacing("&quot;", with: "\"").split(separator: ";").compactMap { part in
            guard let colon = part.firstIndex(of: ":") else { return nil }
            var value = part[part.index(after: colon)...].trimmingCharacters(in: .whitespacesAndNewlines)
            let important = value.lowercased().hasSuffix("!important")
            if important { value = String(value.dropLast("!important".count)).trimmingCharacters(in: .whitespaces) }
            return Declaration(property: part[..<colon].trimmingCharacters(in: .whitespacesAndNewlines).lowercased(), value: value, important: important)
        }
    }

    private static func value(_ text: String) -> Value? {
        let text = text.lowercased()
        if text == "inherit" || text == "currentcolor" { return .inherit }
        if text == "initial" { return .colour(RGBA(css: "black")!) }
        return RGBA(css: text).map(Value.colour)
    }

    /// The last background colour that paints, from `background-color` or the shorthand.
    private static func background(_ declarations: [Declaration]) -> RGBA? {
        let colours = declarations.compactMap { declaration -> RGBA?? in
            switch declaration.property {
            case "background-color": .some(RGBA(css: declaration.value))
            case "background": .some(CSS.tokens(declaration.value).lazy.compactMap { RGBA(css: $0) }.first)
            default: nil
            }
        }
        guard let last = colours.last, let colour = last, colour.alpha > 0 else { return nil }
        return colour
    }

    private static func attributes(_ text: String) -> [String: String] {
        var attributes: [String: String] = [:]
        for match in text.matches(of: /([^\s=>]+)(?:="([^"]*)")?/) where attributes[match.1.lowercased()] == nil {
            attributes[match.1.lowercased()] = match.2.map(String.init) ?? ""
        }
        return attributes
    }
}
