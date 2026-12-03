import FermataSync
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
    /// stay. A rule that keeps a background gets a colour that reads on it, pinned, so it wins
    /// wherever the rule applies (I1).
    @Test func styleSheetRulesAreRewrittenInPlace() throws {
        let link = BodyDarkening.readable(try #require(RGBA(css: "#1155CC")), on: page).cssHex
        let tag = BodyDarkening.readable(PaletteColour.text.light, on: try #require(RGBA(css: "#FFF59D"))).cssHex
        #expect(BodyDarkening.darkened("""
            <style>/* brand */ p.note{color:#000; margin:0} @media (max-width:600px){ .card{background:#FFFFFF;padding:4px} } \
            @font-face{font-family:Brand} a:link{color:#1155CC !important} span.tag{background:#FFF59D}</style><p class="note">Hi</p>
            """) == """
            <style>/* brand */ p.note{color:\(text.cssHex); margin:0} @media (max-width:600px){ .card{padding:4px} } \
            @font-face{font-family:Brand} a:link{color:\(link) !important} span.tag{background:#FFF59D;color:\(tag) !important}</style><p class="note">Hi</p>
            """)
    }

    /// RF-DM-4: in every darkened fixture, and in two hostile ones (dark text in a dark box on an
    /// inline element; near-white text on a near-white block, beside dark text), every run of text
    /// reads at 4.5:1 or more on what it sits on, whatever colour the document can give it.
    @Test func noTextUnderFourAndAHalfInADarkenedDocument() throws {
        let darkened = try BodyFixtures.allNames().filter { try BodyFixtures.look($0) == .darkened }
        #expect(Set(["hostile-dark-box", "hostile-near-white", "fixture-set-plain-email", "gmail-reply", "outlook-desktop"])
            .isSubset(of: darkened))
        let bodies = try darkened.map { ($0, try BodyFixtures.stored($0)) } + (Self.hostileColours + Self.hostileHighlights).map { ($0, $0) }
        for (name, html) in bodies {
            #expect(BodyLookRule.look(ofSanitisedHTML: html) == .darkened, "\(name)")
            let check = TextContrastCheck(darkenedBody: BodyDarkening.darkened(html))
            #expect(!check.runs.isEmpty, "\(name) has text")
            for run in check.runs where run.ratio < 4.5 {
                Issue.record("\(name): “\(run.text)” in \(run.colour.cssHex) on \(run.backdrop.cssHex), \(run.ratio)")
            }
            for rule in check.unreadableRules { Issue.record("\(name): \(rule)") }
        }
    }

    /// M1: invented bodies whose colours CSS reads by its precedence. An important colour wins
    /// over a later one, with or without a space after "!", in any case; `-webkit-text-fill-color`
    /// paints over `color`; `light-dark()` draws its first colour on a page with no dark scheme,
    /// as a darkened page is. Each stayed dark on the dark page before (RF-DM-4).
    static let hostileColours = [
        #"<p style="color:#000 !important;color:#999">Minutes attached.</p>"#,
        #"<p style="color:#000 ! important;color:#999">Minutes attached.</p>"#,
        #"<p style="color:#111 !IMPORTANT ;color:#999">Minutes attached.</p>"#,
        #"<p style="color:#000 !/**/important;color:#999">Minutes attached.</p>"#,
        #"<p style="color:light-dark(#111,#111)">Minutes attached.</p>"#,
        #"<p style="color:light-dark(#111111, #EEEEEE)">Minutes attached.</p>"#,
        #"<p style="-webkit-text-fill-color:#111">Minutes attached.</p>"#,
        #"<p style="color:#999;-webkit-text-fill-color:#111">Minutes <b>attached</b>.</p>"#,
        #"<div style="-webkit-text-fill-color:#111">Minutes <span style="background:yellow">attached</span>.</div>"#,
        #"<style>p.note{color:#000 ! important}</style><p class="note" style="color:#999">Minutes attached.</p>"#,
        #"<style>p.note{-webkit-text-fill-color:#111}</style><p class="note">Minutes attached.</p>"#,
        #"<style>p.note{color:light-dark(#111,#EEE)}</style><p class="note">Minutes attached.</p>"#,
    ]

    /// I1: invented bodies with a highlight a sender's rule paints, and text inside it that sets
    /// its own colour or is a link: the review's pale orange, a dark navy tag, a highlight on hover,
    /// one in a media query, one inside an inline highlight, important colours on both sides, a
    /// text fill colour from outside, a style that hides the rule's background, a `font` colour, a
    /// mark the rule paints over, and one rule's highlight inside another's.
    static let hostileHighlights = [
        #"<style>span.hl{background:#FCE8B2}</style><p>Please <span class="hl">see <a href="https://example.test/plan">the plan</a> and <i style="color:#555">this</i></span>.</p>"#,
        #"<style>span.tag{background:#14213D}</style><p>Due <span class="tag">on <b style="color:#1F2A44">Friday</b></span>.</p>"#,
        #"<style>a:hover{background:yellow}</style><p>Read <a href="https://example.test/">the <b style="color:#555">plan</b></a>.</p>"#,
        #"<style>b.x{background:#14213D}</style><p><span style="background:yellow">Bring <b class="x">the <i>form</i></b> now</span>.</p>"#,
        #"<style>@media (min-width:1px){ span.hl{background:#FCE8B2} }</style><p>See <span class="hl">the <a href="https://example.test/">agenda</a></span>.</p>"#,
        #"<style>span.hl{background:#FCE8B2;color:#555 !important}</style><p>See <span class="hl" style="color:#999 !important">the <u>agenda</u></span>.</p>"#,
        #"<style>span.hl{background:#FCE8B2}</style><p style="-webkit-text-fill-color:#555">See <span class="hl">the <u>agenda</u></span>.</p>"#,
        #"<style>span.hl{background:#FCE8B2}</style><p>See <span class="hl" style="background:transparent;color:#555">the <u>agenda</u></span>.</p>"#,
        ##"<style>span.hl{background:#FCE8B2}</style><p>See <span class="hl"><font color="#555">the agenda</font></span>.</p>"##,
        #"<style>mark.x{background:#14213D}</style><p><mark class="x">Due <a href="https://example.test/">today</a></mark>.</p>"#,
        #"<style>span.a{background:#14213D} span.b{background:#FCE8B2}</style><p><span class="a">Due <span class="b">on <a href="https://example.test/">Friday</a></span></span>.</p>"#,
    ]

    /// I1: a sender's selector is read loosely, and never says no where the browser could pick the
    /// element: escapes and comments as CSS reads them, classes and ids in any ASCII case (a
    /// document with no doctype), `>` as a space, a sibling's compound passed over, pseudo-classes
    /// and attribute tests met, elements the parser adds unwritten met. A pseudo-element other than
    /// the first line or letter picks no text of the page.
    @Test func ruleSelectorsAreReadLoosely() {
        func picks(_ selectors: String, _ name: String, _ classes: String? = nil, id: String? = nil,
                   inside open: [(String, String?)] = []) -> Bool {
            var found = false
            CSSText(selectors + "{color:red}").selectorRules { characters, _ in
                let element = LooseSelector.Element(name: name, classes: classes, id: id)
                let ancestors = open.map { LooseSelector.Element(name: $0.0, classes: $0.1, id: nil) }
                found = LooseSelector.list(characters).contains { $0.mayPick(element, inside: ancestors) }
            }
            return found
        }
        #expect(picks("span.hl", "span", "hl"))
        #expect(picks("SPAN.HL", "span", "hl"))
        #expect(picks("span.hl", "span", "x HL y"))
        #expect(picks(#"sp\61 n.h\6c"#, "span", "hl"))
        #expect(picks(#"span.a\.b"#, "span", "a.b"))
        #expect(!picks(#"span.a\.b"#, "span", "a b"))
        #expect(picks("span/**/.hl", "span", "hl"))
        #expect(picks("span#Tag", "span", id: "tag"))
        #expect(picks("a:hover", "a"))
        #expect(picks("span[title='a, b'].hl:not(.x)", "span", "hl x"))
        #expect(picks("p, span.hl", "span", "hl"))
        #expect(picks("div.card > span.hl", "span", "hl", inside: [("div", "card"), ("p", nil)]))
        #expect(!picks("div.card span.hl", "span", "hl", inside: [("div", "other")]))
        #expect(picks("h1 + span.hl", "span", "hl", inside: [("div", nil)]))
        #expect(picks("div.card h1 ~ span.hl", "span", "hl", inside: [("div", "card")]))
        #expect(!picks("div.card h1 ~ span.hl", "span", "hl", inside: [("div", "other")]))
        #expect(picks("body table tbody tr span.hl", "span", "hl", inside: [("table", nil)]))
        #expect(picks("span.hl::first-line", "span", "hl"))
        #expect(picks("<!-- span.hl", "span", "hl"))
        #expect(!picks("span.hl::before", "span", "hl"))
        #expect(!picks("span.hl:after", "span", "hl"))
        #expect(!picks("span.hl", "b", "hl"))
        #expect(!picks("span.hl", "span", "h"))
    }

    /// I1: a rule's highlight keeps its own colour, pinned, and the text inside follows it, links
    /// and coloured text included, so all of it reads whether the rule applies or not.
    @Test func ruleHighlightPinsItsColourAndTheTextInside() {
        let html = #"<style>span.hl{background:#FCE8B2}</style><span class="hl">see <a href="https://example.test/">the plan</a> and <i style="color:#555">this</i></span>"#
        let dark = PaletteColour.text.light.cssHex
        #expect(BodyDarkening.darkened(html) == #"""
            <style>span.hl{background:#FCE8B2;color:\#(dark) !important}</style><span class="hl">see \#
            <a href="https://example.test/" style="color:inherit !important">the plan</a> and <i style="color:inherit !important">this</i></span>
            """#)
    }

    /// I2: CSS is read as WebKit read it in a dark web view (probe, DM5 fix round 1): character
    /// references in a style attribute are decoded first; comments, strings, escapes and `url()`
    /// are read as CSS reads them; "!important" may have space or a comment after the "!".
    @Test func declarationsAreReadAsWebKitReadsThem() {
        func colour(_ style: String) -> String? { CSS.winning("color", in: CSS.declarations(attribute: style))?.value }
        #expect(colour("color:#000000 ! important;color:#999999") == "#000000")
        #expect(colour("color:#000000 !/**/important;color:#999999") == "#000000")
        #expect(colour("color:#000000 !IMPORTANT ;color:#999999") == "#000000")
        #expect(colour("color:#000000;color:#999999") == "#999999")
        #expect(colour("background:#fff/*;color:#ff0000;x:*/") == nil)
        #expect(CSS.declarations(attribute: "background:#fff/*;color:#ff0000;x:*/").map(\.value) == ["#fff"])
        #expect(colour("color&colon;#ff0000") == "#ff0000")
        #expect(colour("x:1&#59;color:#ff0000") == "#ff0000")
        #expect(colour("color:&#35;ff0000") == "#ff0000")
        #expect(colour(#"\63 olor:#ff0000"#) == "#ff0000")
        #expect(colour(#"content:"/*";color:#ff0000"#) == "#ff0000")
        #expect(colour("background:url(https://images.example.test/a/*b.png);color:#ff0000") == "#ff0000")
        #expect(colour("x:&eacute;;color:#ff0000") == "#ff0000")
        // In a style sheet references are not decoded, as the browser leaves them.
        #expect(CSS.winning("color", in: CSS.declarations("color&colon;#ff0000")) == nil)
    }

    /// I2: dropping a white background never brings hidden CSS to life. A declaration is dropped
    /// whole, as the browser reads it, comments and all, or not at all; every copy of a style
    /// attribute goes with it.
    @Test func droppingADeclarationBringsNothingToLife() {
        let image = "background-image:url(data:image/png;base64,AAAA)"
        let hidden = [
            #"<span style="background:#fff/*;\#(image);x:*/">a</span>"#,
            #"<span style="background:#fff/&ast;;\#(image);x:&ast;/">a</span>"#,
            #"<span style="background:#fff/&#42;;\#(image);x:&#x2A;/">a</span>"#,
            #"<span style="background:#fff" style="\#(image)">a</span>"#,
        ]
        for html in hidden {
            #expect(BodyDarkening.darkened(html) == "<span>a</span>", "\(html)")
        }
        // A string opened by a reference makes the whole declaration one the browser drops: kept.
        let string = #"<span style="background:white &#34;;\#(image);x:&#34;">a</span>"#
        #expect(BodyDarkening.darkened(string) == string)
        // In a style sheet a comment mark inside a string opens no comment: the white still goes.
        #expect(BodyDarkening.darkened(#"<style>p{content:"/*";background:#fff;x:"*/"}</style><p>a</p>"#)
            == #"<style>p{content:"/*";x:"*/"}</style><p>a</p>"#)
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

    /// Invented hostile tags whose names run on past ASCII. The sanitiser keeps each, since its
    /// name is not one it drops, and WebKit draws each as an unknown element.
    static let hostileNames = [
        #"<scriptä style="color:#000">a</scriptä>"#,
        #"<SCRIPTÄ style="color:#000">a</SCRIPTÄ>"#,
        #"<iframeé srcdoc="<p>hi</p>" style="color:#000">b</iframeé>"#,
        #"<linkø rel="preconnect" href="https://tracker.example.test/" style="background:#fff">"#,
        #"<metaß http-equiv="refresh" content="0;url=https://example.test/" style="background-color:white">"#,
        #"<baseü href="https://example.test/" style="background:#fff">"#,
        #"<styleä style="color:#000">c</styleä>"#,
        #"<formé action="https://example.test/" style="color:#000">d</formé>"#,
        #"<objectä data="https://example.test/x" style="background:#fff"></objectä>"#,
        #"<embedä src="https://example.test/x" style="background:#fff">"#,
        #"<textareaä style="color:#000">e</textareaä>"#,
        #"<script٣ style="color:#000">f</script٣>"#,
        #"<p style="color:#000">g <spanä style="background:#fff;color:#333">h</spanä> <b>i</b></p>"#,
        #"<plaintextä style="color:#000">j"#,
    ]

    /// C1: the rewrite changes a tag's colours and nothing else. Read as a browser reads them, the
    /// darkened document has the same tags, in the same order, with the same names and the same
    /// attributes but for `style`, `bgcolor` and the colour attributes, and the same text. Over
    /// every fixture and every hostile tag; none of them brings in a tag that was not there.
    @Test func darkeningKeepsEveryTagAsTheBrowserReadsIt() throws {
        let fixtures = try BodyFixtures.allNames().map { try BodyFixtures.stored($0) }
        let hostile = Self.hostileNames.map(HTMLSanitizer.sanitize)
        #expect(hostile.allSatisfy { $0.contains("style=") }, "the sanitiser keeps them")
        for html in fixtures + hostile + [hostile.joined()] {
            let darkened = BodyDarkening.darkened(html)
            let (before, after) = (BrowserTokens.read(html), BrowserTokens.read(darkened))
            #expect(after.map(\.withoutColours) == before.map(\.withoutColours), "\(html.prefix(80))")
            for name in ["script", "iframe", "link", "meta", "base", "style", "form", "object", "embed", "textarea", "plaintext"] {
                #expect(after.filter { $0.isStart(name) }.count == before.filter { $0.isStart(name) }.count, "\(name) in \(html.prefix(60))")
            }
        }
        // What can be darkened still is: the paragraph's black and the white behind the bold.
        let mixed = BodyDarkening.darkened(HTMLSanitizer.sanitize(#"<p style="color:#000">g <b style="background:#fff">i</b></p>"#))
        #expect(mixed == #"<p style="color:\#(text.cssHex)">g <b>i</b></p>"#)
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
/// - a background comes from the element's style, else from the last rule that may pick it and
///   paints one, else from `bgcolor`, drawn over what lies beneath. A style that sets any
///   background hides a rule's. On a rule's background the rules that may pick the element are
///   taken to apply, and CSS's order decides its colour and its text fill colour: an important
///   inline one, then important rules', then the inline one, then the rules'.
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
        /// The text fill colours it may have, own or inherited, which paint over `colours`; nil
        /// where none is in effect and the text is drawn in its colour.
        var fills: [RGBA?] = [nil]
        let backdrop: RGBA
    }

    private struct Rule {
        let selectors: [String]
        let colour: Value?
        let important: Bool
        /// The text fill colour it sets, as written, which paints over the colour.
        let fill: String?
        let fillImportant: Bool
        /// The background it paints.
        let background: RGBA?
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
                let colour = Self.winning("color", in: declarations)
                let fill = Self.winning("-webkit-text-fill-color", in: declarations)
                rules.append(Rule(selectors: selectors.split(separator: ",").map { $0.trimmingCharacters(in: .whitespacesAndNewlines) },
                                  colour: colour.flatMap { Self.value($0.value) }, important: colour?.important ?? false,
                                  fill: fill?.value, fillImportant: fill?.important ?? false, background: Self.background(declarations)))
                if let background = Self.background(declarations) {
                    let backdrop = background.flattened(onto: Self.page)
                    let painted = [fill, colour].compactMap { $0 }.first { $0.value.lowercased() != "currentcolor" }
                    let shown = painted.flatMap { Self.value($0.value) }.flatMap { value -> RGBA? in
                        if case .colour(let colour) = value { return colour }
                        return nil
                    }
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
        for colour in element.fills.flatMap({ $0.map { [$0] } ?? element.colours }) {
            runs.append(Run(text: String(visible.prefix(40)), colour: colour.flattened(onto: element.backdrop), backdrop: element.backdrop))
        }
    }

    private static func element(_ name: String, attributes: [String: String], in open: [Element], rules: [Rule]) -> Element {
        let parent = open.last!
        let style = declarations(attributes["style"] ?? "")
        let classes = Set((attributes["class"] ?? "").split(whereSeparator: \.isWhitespace).map(String.init))
        let id = attributes["id"]

        let ancestors = Array(open.dropFirst())
        let picking = rules.filter { rule in rule.selectors.contains { selects($0, name: name, classes: classes, id: id, ancestors: ancestors) } }
        let styleSetsBackground = style.contains { $0.property == "background" || $0.property == "background-color" }
        let paintingRule = styleSetsBackground ? nil : picking.last(where: { $0.background != nil })
        var backdrop = parent.backdrop
        if let background = background(style) ?? paintingRule?.background
            ?? attributes["bgcolor"].flatMap({ RGBA(css: $0) ?? RGBA(css: "#" + $0) }) {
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
        let inline = winning("color", in: style)
        let matching = picking.filter { $0.colour != nil }
        let attribute = ["font": "color", "basefont": "color", "body": "text"][name].flatMap { attributes[$0] }.flatMap { RGBA(css: $0) }
        let inlineValue = inline.flatMap { value($0.value) }
        var colours: [RGBA]
        if paintingRule != nil, let inline, inline.important, let inlineValue {
            colours = resolved(inlineValue)
        } else if paintingRule != nil, matching.contains(where: \.important) {
            colours = matching.filter(\.important).flatMap { resolved($0.colour!) }
        } else if paintingRule != nil, let inlineValue {
            colours = resolved(inlineValue)
        } else if let inline, let value = value(inline.value) {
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

        // The fill colour paints over the colour: the inline one, beside any an important rule may
        // set; else any a rule may set, or the parent's where the rule does not apply; else the
        // parent's. currentColor draws the text in its colour again.
        func fill(_ text: String) -> [RGBA?] {
            let text = text.lowercased().trimmingCharacters(in: .whitespaces)
            if text == "currentcolor" { return [nil] }
            guard case .colour(let colour)? = value(text) else { return parent.fills }
            return [colour]
        }
        let inlineFill = winning("-webkit-text-fill-color", in: style)
        let fillRules = picking.filter { $0.fill != nil }
        let fills: [RGBA?]
        if paintingRule != nil {
            // On a rule's background, as for the colour.
            if let inlineFill, inlineFill.important {
                fills = fill(inlineFill.value)
            } else if fillRules.contains(where: \.fillImportant) {
                fills = fillRules.filter(\.fillImportant).flatMap { fill($0.fill!) }
            } else if let inlineFill {
                fills = fill(inlineFill.value)
            } else if !fillRules.isEmpty {
                fills = fillRules.flatMap { fill($0.fill!) }
            } else {
                fills = parent.fills
            }
        } else if let inlineFill {
            fills = fill(inlineFill.value) + fillRules.filter { $0.fillImportant && !inlineFill.important }.flatMap { fill($0.fill!) }
        } else if !fillRules.isEmpty {
            fills = fillRules.flatMap { fill($0.fill!) } + parent.fills
        } else {
            fills = parent.fills
        }
        return Element(name: name, classes: classes, id: id, colours: colours, fills: fills, backdrop: backdrop)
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

    /// A style's declarations, its comments gone; "!important" may have space after the "!".
    private static func declarations(_ text: String) -> [Declaration] {
        text.replacing("&quot;", with: "\"").replacing(/\/\*[\s\S]*?(\*\/|$)/, with: " ").split(separator: ";").compactMap { part in
            guard let colon = part.firstIndex(of: ":") else { return nil }
            var value = part[part.index(after: colon)...].trimmingCharacters(in: .whitespacesAndNewlines)
            let important = value.firstMatch(of: /(?i)!\s*important\s*$/)
            if let important { value = String(value[..<important.range.lowerBound]).trimmingCharacters(in: .whitespaces) }
            return Declaration(property: part[..<colon].trimmingCharacters(in: .whitespacesAndNewlines).lowercased(), value: value,
                               important: important != nil)
        }
    }

    /// The declaration CSS applies of `property`: the last important one, else the last.
    private static func winning(_ property: String, in declarations: [Declaration]) -> Declaration? {
        let all = declarations.filter { $0.property == property }
        return all.last(where: \.important) ?? all.last
    }

    /// A colour as CSS reads it. `light-dark()` draws its first colour on a page with no dark
    /// colour scheme, as a darkened page is.
    private static func value(_ text: String) -> Value? {
        let text = text.lowercased().trimmingCharacters(in: .whitespaces)
        if text == "inherit" || text == "currentcolor" { return .inherit }
        if text == "initial" { return .colour(RGBA(css: "black")!) }
        if let pair = text.firstMatch(of: /^light-dark\((.*),(.*)\)$/) { return value(String(pair.1)) }
        return RGBA(css: text).map(Value.colour)
    }

    /// The background colour that paints, from `background-color` or the shorthand: the last
    /// important one, else the last.
    private static func background(_ declarations: [Declaration]) -> RGBA? {
        func colour(_ text: String) -> RGBA? {
            if case .colour(let colour)? = value(text) { return colour }
            return nil
        }
        let ordered = declarations.filter { !$0.important } + declarations.filter(\.important)
        let colours = ordered.compactMap { declaration -> RGBA?? in
            switch declaration.property {
            case "background-color": .some(colour(declaration.value))
            case "background": .some(CSS.tokens(declaration.value).lazy.compactMap(colour).first)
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

/// A document's tokens as a browser's tokenizer reads them (HTML, section 13.2.5), enough to
/// compare two documents. A tag name runs from the ASCII letter after "<" or "</" to whitespace,
/// "/" or ">"; an attribute value is read whole, quoted or not; comments and bogus comments are
/// passed over; raw-text elements hold text up to their own end tag, and plaintext to the end.
struct BrowserTokens {
    enum Token: Equatable {
        case start(String, [Attribute])
        case end(String)
        case text(String)
        case rawText(String)

        /// The token without what darkening may change: the colour attributes of a start tag. A
        /// style sheet's text is read as empty, since darkening rewrites it.
        var withoutColours: Token {
            switch self {
            case .start(let name, let attributes):
                .start(name, attributes.filter { !["style", "bgcolor", "color", "text"].contains($0.name) })
            default: self
            }
        }

        func isStart(_ wanted: String) -> Bool {
            if case .start(let name, _) = self { return name == wanted }
            return false
        }
    }

    struct Attribute: Equatable {
        let name: String
        let value: String?
    }

    static let rawText: Set<String> = ["style", "script", "textarea", "title", "xmp", "iframe", "noembed", "noframes", "noscript"]

    static func read(_ html: String) -> [Token] {
        let text = Array(html.unicodeScalars)
        var tokens: [Token] = []
        var pending = ""
        var index = 0
        func isSpace(_ scalar: Unicode.Scalar) -> Bool { ["\t", "\n", "\u{0C}", "\r", " "].contains(scalar) }
        func isASCIILetter(_ scalar: Unicode.Scalar) -> Bool { ("a"..."z").contains(scalar) || ("A"..."Z").contains(scalar) }
        func lower(_ scalars: ArraySlice<Unicode.Scalar>) -> String {
            String(String.UnicodeScalarView(scalars.map { ("A"..."Z").contains($0) ? Unicode.Scalar($0.value + 32)! : $0 }))
        }
        func flush() {
            if !pending.isEmpty { tokens.append(.text(pending)) }
            pending = ""
        }
        func skip(past end: Unicode.Scalar) {
            while index < text.count, text[index] != end { index += 1 }
            index = min(index + 1, text.count)
        }
        while index < text.count {
            guard text[index] == "<", index + 1 < text.count else {
                pending.unicodeScalars.append(text[index])
                index += 1
                continue
            }
            let next = text[index + 1]
            if text[index...].starts(with: "<!--".unicodeScalars) {
                flush()
                index += 4
                while index < text.count, !text[index...].starts(with: "-->".unicodeScalars) { index += 1 }
                index = min(index + 3, text.count)
            } else if next == "!" || next == "?" || (next == "/" && !(index + 2 < text.count && isASCIILetter(text[index + 2]))) {
                if next == "/", index + 2 < text.count, text[index + 2] == ">" {
                    index += 3
                    continue
                }
                flush()
                skip(past: ">")
            } else if next == "/" || isASCIILetter(next) {
                flush()
                let closing = next == "/"
                index += closing ? 2 : 1
                let nameStart = index
                while index < text.count, !isSpace(text[index]), text[index] != "/", text[index] != ">" { index += 1 }
                let name = lower(text[nameStart..<index])
                var attributes: [Attribute] = []
                while index < text.count {
                    while index < text.count, isSpace(text[index]) || text[index] == "/" { index += 1 }
                    guard index < text.count, text[index] != ">" else { break }
                    let attributeStart = index
                    index += 1
                    while index < text.count, !isSpace(text[index]), !"/>=".unicodeScalars.contains(text[index]) { index += 1 }
                    let attribute = lower(text[attributeStart..<index])
                    while index < text.count, isSpace(text[index]) { index += 1 }
                    var value: String?
                    if index < text.count, text[index] == "=" {
                        index += 1
                        while index < text.count, isSpace(text[index]) { index += 1 }
                        if index < text.count, text[index] == "\"" || text[index] == "'" {
                            let quote = text[index]
                            let valueStart = index + 1
                            index = valueStart
                            while index < text.count, text[index] != quote { index += 1 }
                            value = String(String.UnicodeScalarView(text[valueStart..<index]))
                            index = min(index + 1, text.count)
                        } else {
                            let valueStart = index
                            while index < text.count, !isSpace(text[index]), text[index] != ">" { index += 1 }
                            value = String(String.UnicodeScalarView(text[valueStart..<index]))
                        }
                    }
                    if !closing { attributes.append(Attribute(name: attribute, value: value)) }
                }
                index = min(index + 1, text.count)
                tokens.append(closing ? .end(name) : .start(name, attributes))
                if !closing, name == "plaintext" {
                    tokens.append(.rawText(String(String.UnicodeScalarView(text[index...]))))
                    index = text.count
                } else if !closing, rawText.contains(name) {
                    let contentStart = index
                    let close = Array(("</" + name).unicodeScalars)
                    while index < text.count {
                        if lower(text[index..<min(index + close.count, text.count)]) == "</" + name,
                            index + close.count >= text.count || isSpace(text[index + close.count]) || "/>".unicodeScalars.contains(text[index + close.count]) {
                            break
                        }
                        index += 1
                    }
                    tokens.append(.rawText(name == "style" ? "" : String(String.UnicodeScalarView(text[contentStart..<index]))))
                }
            } else {
                pending.unicodeScalars.append(text[index])
                index += 1
            }
        }
        flush()
        return tokens
    }
}
