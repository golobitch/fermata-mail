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
        // HTML reads a colour attribute by rules of its own, which know no system colour
        // (`colourAttributesAreReadAsTheBrowserReadsThem`).
        if RGBA(css: colour) != nil, !colour.hasPrefix("rgb"), colour != "windowtext" {
            #expect(BodyDarkening.darkened(#"<font color="\#(colour)">a</font>"#) == #"<font color="\#(text.cssHex)">a</font>"#)
        }
    }

    /// Gmail's grey signature, Outlook's link and visited colours, a red and a green: each keeps its
    /// hue and is lightened only until it reads at 4.5:1 on the page.
    @Test(arguments: ["#CC0000", "#1155CC", "#0B6623", "#5F6368", "rgb(96,96,96)", "#467886", "#96607D", "#7A1410"])
    func otherColoursKeepHueAndReachFourAndAHalf(_ written: String) throws {
        let original = try #require(RGBA(css: written))
        let darkened = try #require(BodyDarkening.darkened(#"<span style="color:\#(written)">a</span>"#))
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

    /// Round 2: `bgcolor`, `color` and `text` are read by HTML's rules for a legacy colour, as the
    /// browser reads them: "fff" is #0F0F0F and "windowtext" #0D0E00, so a cell the rule takes for
    /// white is kept as the near-black it is, and its text made to read on it.
    @Test func colourAttributesAreReadAsTheBrowserReadsThem() throws {
        let read = { (value: String) in Painted.browserLegacyColour(value)?.cssHex }
        #expect(read("fff") == "#0F0F0F")
        #expect(read("#fff") == "#FFFFFF")
        #expect(read(" #FFFFFF ") == "#FFFFFF")
        #expect(read("ffffe0") == "#FFFFE0")
        #expect(read("White") == "#FFFFFF")
        #expect(read("windowtext") == "#0D0E00")
        #expect(read("chucknorris") == "#C00000")
        #expect(read("#1A2B3C4D5E6F7") == "#1AC46F")
        #expect(read("#000a000b000c") == "#0A0B0C")
        #expect(read("  ") == "#000000")
        #expect(read("") == nil)
        #expect(read("transparent") == nil)
        let cell = BodyDarkening.readable(PaletteColour.text.light, on: try #require(RGBA(css: "#0F0F0F"))).cssHex
        // In a table: HTML drops a cell outside one (RF-DM-4).
        #expect(BodyDarkening.darkened(#"<table><tr><td bgcolor="fff">a</td></tr></table>"#)
            == #"<table><tr><td style="color:\#(cell) !important" bgcolor="fff">a</td></tr></table>"#)
        let font = BodyDarkening.readable(try #require(RGBA(css: "#0D0E00")), on: page).cssHex
        #expect(BodyDarkening.darkened(#"<font color="windowtext">a</font>"#) == #"<font color="\#(font)">a</font>"#)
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

        let coloured = try #require(BodyDarkening.darkened(try BodyFixtures.stored("coloured-link")))
        let link = try #require(coloured.firstMatch(of: /<a href="https:\/\/example.test\/agenda" style="color:(#[0-9A-F]{6})">/))
        let shown = try #require(RGBA(css: String(link.1)))
        let sent = try #require(RGBA(css: "#1155CC"))
        #expect(ColourMath.contrast(shown, page) >= 4.5)
        #expect(abs(ColourMath.oklab(of: shown).hue - ColourMath.oklab(of: sent).hue) < 3)
    }

    /// The fixture's yellow, its named yellow, Gmail's pale orange and a mark: each keeps its
    /// background, and its text is the light appearance's dark `text`, which reads on all four.
    @Test func highlightKeepsItsBackgroundAndDarkText() throws {
        let darkened = try #require(BodyDarkening.darkened(try BodyFixtures.stored("highlight")))
        let dark = "color:\(PaletteColour.text.light.cssHex) !important"
        #expect(darkened.contains(#"<span style="background-color:rgb(255,255,0);\#(dark)">Friday 11 December</span>"#))
        #expect(darkened.contains(#"<span style="background:yellow;\#(dark)">budget stays as it is</span>"#))
        #expect(darkened.contains(#"<b style="background-color:#FCE8B2;\#(dark)">bring the signed form</b>"#))
        #expect(darkened.contains(#"<mark style="\#(dark)">the room key</mark>"#))

        // A link on a highlight takes the highlight's text, rather than accentText on yellow.
        let link = BodyDarkening.darkened(#"<span style="background:yellow">See <a href="https://example.test/">the plan</a></span>"#)
        #expect(link == #"<span style="background:yellow;\#(dark)">See <a style="color:inherit !important" href="https://example.test/">the plan</a></span>"#)
    }

    @Test func imagesAreUntouched() throws {
        let html = #"""
            <p style="color:#000"><img src="https://images.example.test/a.png" width="120" height="40" alt="Logo" style="background:#FFFFFF;color:#000"> \#
            <span style="background-image:url(&quot;https://images.example.test/dots.png&quot;);color:#000">dots</span> \#
            <span style="background:#FFFFFF url(https://images.example.test/paper.png) repeat">paper</span> \#
            <img src="data:image/png;base64,iVBORw0KGgo=" width="10" height="10"></p>\#
            <style>.badge{background:#FFFFFF url(https://images.example.test/b.png);color:#000}</style>
            """#
        let darkened = try #require(BodyDarkening.darkened(html))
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
        let shownInOwnColours = Self.hostileColoursShownInOwnColours + Self.hostileHighlightsShownInOwnColours
        for (name, html) in bodies {
            #expect(BodyLookRule.look(ofSanitisedHTML: html) == .darkened, "\(name)")
            guard let darkenedBody = BodyDarkening.darkened(html) else {
                // Round 3: only a body whose colours darkening can't read by CSS's rules is shown in
                // its own colours, on the light page; and (I1) one with a block inside a highlight.
                #expect(shownInOwnColours.contains(html), "\(name) gave no darkened document")
                #expect(BodyDrawing(ofSanitisedHTML: html, in: .dark) == .ownColours, "\(name)")
                continue
            }
            #expect(!shownInOwnColours.contains(html), "\(name) was darkened")
            let check = TextContrastCheck(darkenedBody: darkenedBody)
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
        // N3 (round 2): a later declaration the browser drops, its value invalid, hides none of these.
        #"<p style="color:#000;color:junk">Minutes attached.</p>"#,
        #"<p style="color:#000 !important;color:junk !important">Minutes attached.</p>"#,
        #"<p style="color:#000;color:#12345">Minutes attached.</p>"#,
        #"<p style="-webkit-text-fill-color:#111;-webkit-text-fill-color:junk">Minutes attached.</p>"#,
        #"<p>Due <span style="background-color:#FCE8B2;background:junk">on <b>Friday</b></span>.</p>"#,
        #"<style>p.note{color:#000;color:junk}</style><p class="note">Minutes attached.</p>"#,
        // Round 3: CSS reads CR LF, CR and FF as LF and as whitespace, and nothing else: not VT,
        // not a no-break space.
        #"<div style="background:#ffffff&#13;&#10;none">Minutes attached.</div>"#,
        #"<div style="background:#ffffff&#12;none">Minutes attached.</div>"#,
        #"<p style="color:#000;color:light-dark(#fff&#11;,#fff)">Minutes attached.</p>"#,
        "<div style=\"\u{A0}color:#000;background:#fff\">Minutes attached.</div>",
        // Round 4, ruling C: HTML reads a raw CR as LF before it decodes the reference after it,
        // so the string ends at the second LF, and the colour after it applies.
        "<p style=\"x:'\\\r&#10;;color:#000;y:'\">Minutes attached.</p>",
        // Round 4: WebKit paints `bgcolor` on the body, tables, their parts and marquee alone; on a
        // span or a bold it paints nothing, so their text is on the page (probe).
        ##"<p>Due <span bgcolor="#ffff00">Friday</span>, in <b bgcolor="#FCE8B2">room 4</b>.</p>"##,
    ] + hostileColoursShownInOwnColours

    /// Round 3: colours and backgrounds that hold a character outside ASCII, which CSS reads by
    /// ASCII rules where Swift's strings don't: a fullwidth digit is no hex digit and the Kelvin
    /// sign no "k". Darkening can't be sure what the browser keeps, so each is shown in its own
    /// colours.
    ///
    /// Round 4: `all`, which sets the colour back to WebKit's own style sheet's (a link's #0000EE)
    /// or to black (ruling A); and an escape outside a string, here one that makes `url(` of
    /// `u\rl(`, so the comment the walk would read is part of a URL to WebKit (ruling B).
    static let hostileColoursShownInOwnColours = [
        #"<p>Due <span style="display:contents;background:#ffff00">Friday</span>.</p>"#,
        #"<p>Due <span style="visibility:hidden;background:#ffff00"><b style="visibility:visible">Friday</b></span>.</p>"#,
        #"<p>Due <mark style="display:contents">Friday</mark>.</p>"#,
        #"<p style="color:#000;color:#ＦＦＦ">Minutes attached.</p>"#,
        "<p style=\"color:#000;color:pin\u{212A}\">Minutes attached.</p>",
        #"<style>p{color:#000;color:#ＦＦＦ}</style><p>Minutes attached.</p>"#,
        #"<div style="background:#fff;background:#０００">Minutes attached.</div>"#,
        #"<p><a href="https://example.test/" style="all:revert">the plan</a></p>"#,
        #"<p><a href="https://example.test/" style="all:revert-layer">the plan</a></p>"#,
        #"<style>a{all:revert}</style><p><a href="https://example.test/">the plan</a></p>"#,
        #"<p style="all:initial">Minutes attached.</p>"#,
        #"<p style="x:u\rl(x/*);color:#000;y:*/)">Minutes attached.</p>"#,
        #"<p style="x:\75 rl(x/*);color:#000;y:*/)">Minutes attached.</p>"#,
        #"<p style="x:u&#92;rl(x/*);color:#000;y:*/)">Minutes attached.</p>"#,
        #"<style>p{x:u\rl(x/*);color:#000;y:*/)}</style><p>Minutes attached.</p>"#,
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
        // Round 3: HTML splits a class list at CR and LF too.
        "<style>span.hl{background:#FCE8B2}</style><p>Please <span class=\"x\r\nhl\">see <i style=\"color:#555\">this</i></span>.</p>",
    ] + hostileHighlightsShownInOwnColours + highlightsThatStillDarken

    /// Final review, I1: a block inside a highlight an inline paints. WebKit paints an inline's
    /// background behind its own lines alone, so the block's text sits on the page, in the dark
    /// colour that reads on the highlight. A block by its name, by its style or by a rule, a float
    /// and an absolute position; under a style's highlight, a rule's, a mark's and a `font`'s. Each
    /// is shown in its own colours.
    static let hostileHighlightsShownInOwnColours = [
        #"<div><span style="background-color:rgb(255,255,0)">see<div>Friday</div></span></div>"#,
        #"<style>span.hl{background:#FCE8B2}</style><div><span class="hl">see<div>Friday</div></span></div>"#,
        #"<div><mark>Due<div>Friday</div></mark></div>"#,
        #"<div><font style="background:#ffff00">Due<ul><li>Friday</li></ul></font></div>"#,
        #"<div><span style="background:#ffff00">Due<table><tr><td>Friday</td></tr></table></span></div>"#,
        #"<div><span style="background:#ffff00">Due <b>on <p>Friday</p></b></span></div>"#,
        #"<div><span style="background:#ffff00">Due <i style="display:block">Friday</i></span></div>"#,
        #"<div><span style="background:#ffff00">Due <i style="DISPLAY:Inline-Block">Friday</i></span></div>"#,
        #"<div><span style="background:#ffff00">Due <i style="float:left">Friday</i></span></div>"#,
        #"<div><span style="background:#ffff00">Due <i style="position:absolute">Friday</i></span></div>"#,
        #"<style>i.when{display:block}</style><div><span style="background:#ffff00">Due <i class="when">Friday</i></span></div>"#,
        #"<style>@media (min-width:1px){ i{float:right} }</style><div><span style="background:#ffff00">Due <i>Friday</i></span></div>"#,
    ]

    /// I1's controls: inline content on a highlight, a block holding one, an element whose style
    /// lays it out inline or hides it, an image laid out as a block, Outlook's empty `o:p`, and a
    /// rule's block outside the highlight. Each is darkened, and reads.
    static let highlightsThatStillDarken = [
        #"<div><span style="background:#ffff00">Due <b>on</b><br><i>Friday</i></span></div>"#,
        #"<p class="MsoNormal"><span style="background:yellow;mso-highlight:yellow">Due on Friday<o:p></o:p></span></p>"#,
        #"<div><p><span style="background:#ffff00">Due on Friday</span></p></div>"#,
        #"<div><span style="background:#ffff00">Due <div style="display:inline">on Friday</div></span></div>"#,
        #"<div><span style="background:#ffff00">Due on Friday<div style="display:none">Hidden</div></span></div>"#,
        #"<div><span style="background:#ffff00">Due <i style="float:none;position:static">on Friday</i></span></div>"#,
        #"<div><span style="background:#ffff00">Due <img src="cid:plan@example.test" style="display:block" width="20" height="20"></span></div>"#,
        #"<style>i.when{display:block}</style><div><span style="background:#ffff00">Due</span> <i class="when">Friday</i></div>"#,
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
            <a style="color:inherit !important" href="https://example.test/">the plan</a> and <i style="color:inherit !important">this</i></span>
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
            #"<span style="background:#fff/&#42;;\#(image);x:&#x2A;/">a</span>"#,
            #"<span style="background:#fff &#0000000047;&#0000000042;;\#(image);x:&#0000000042;&#0000000047;">a</span>"#,
            #"<span style="background:#fff" style="\#(image)">a</span>"#,
        ]
        for html in hidden {
            #expect(BodyDarkening.darkened(html) == "<span>a</span>", "\(html)")
        }
        // A named reference other than the five darkening reads, in a value it must change: the
        // email is shown in its own colours (round 2, rule c).
        #expect(BodyDarkening.darkened(#"<span style="background:#fff/&ast;;\#(image);x:&ast;/">a</span>"#) == nil)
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
            guard let darkened = BodyDarkening.darkened(html) else { continue }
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
        let markup = Self.hostileMarkup + Self.hostileMarkup.map(HTMLSanitizer.sanitize)
        let styles = Self.hostileColours + Self.hostileHighlights
        for html in fixtures + hostile + [hostile.joined()] + markup + styles {
            // Darkened as the browser reads it, or not at all.
            guard let darkened = BodyDarkening.darkened(html) else { continue }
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

    /// N1 and the reviews' other probes (DM5 fix rounds 1 and 2): invented markup the browser reads
    /// as a comment, a bogus comment, a doctype, a value or raw text, which a rewrite that misread
    /// it would split, and comments that end at once.
    static let hostileMarkup = [
        #"<p><?x <i style="background:yellow" title="> <!-- ">a<span x-->b</span><b title="--><iframe srcdoc=&quot;<p>hi</p>&quot;></iframe>">c</b></i></p>"#,
        #"<p></ x <i style="background:yellow" title="> <!-- ">a<span x-->b</span><b title="--><meta http-equiv=refresh content=0;url=https://example.test/>">c</b></i></p>"#,
        #"<p><?x <i style="background:yellow" title="> <!-- ">a<span x--!>b</span><b title="--!><iframe srcdoc=x></iframe>">c</b></i></p>"#,
        #"<p><!x <i style="background:yellow" title="> <!-- ">a<span x-->b</span><b title="--><iframe srcdoc=x></iframe>">c</b></i></p>"#,
        #"<p><![CDATA[ <i style="background:yellow" title="> <!-- ">a<span x-->b</span><b title="--><iframe srcdoc=x></iframe>">c</b></i></p>"#,
        #"<!DOCTYPE html x="> <!-- "><p style="background:yellow">a<span x-->b</span><b title="--><iframe srcdoc=x></iframe>">c</b></p>"#,
        #"<p style="color:#000">a<!-->b<span style="color:#000">c</span><!--->d<i style="color:#000">e</i></p>"#,
        #"<span title="<script>" style="color:#000">a</span><b title='<iframe srcdoc=x>' style="color:#000">b</b>"#,
        #"<span style="color:#000" x="<scr" y="ipt>">a</span>"#,
        #"<span style="color:#000;x:'<!--'">a</span><i style="color:#000">b</i><!-- c --><b style="color:#000">d</b>"#,
        #"<p style="color:#000">a</p title="<i style='color:#000'>"><span style="color:#000">b</ span></1x><i style="color:#000">c</i>"#,
        #"<title><b style="color:#000"></title><textarea><i style="background:yellow"></textarea><xmp><span style="color:#000"></xmp><p style="color:#000">a</p>"#,
        #"<span =style="background:yellow" style="color:#000">a</span>"#,
        ##"<td style="background:#fff"x=1>a</td><td bgcolor="#fff"y=2>b</td>"##,
        #"<!--[if mso]><p style="color:#000">a</p><![endif]--><![if !supportLists]><span style="color:#000">1.</span><![endif]><?xml:namespace prefix = o ns = "urn:schemas-microsoft-com:office:office" /><o:p style="color:#000">b</o:p>"#,
    ]

    /// Round 2: markup the walk can't follow as the browser reads it (foreign content's CDATA and
    /// style, script data, a select, plaintext, a noscript) is never darkened.
    static let unfollowedMarkup = [
        #"<svg><![CDATA[ x > <i style="background:yellow" title="]]>">a<span x-->b</span>]]></svg><p style="color:#000">c</p>"#,
        #"<p style="color:#000">a</p><math><style><b style="color:#000">b</b></style></math>"#,
        #"<p style="color:#000">a</p><SVG><desc>b</desc></SVG>"#,
        #"<p style="color:#000">a</p><select><style></select><b title="</style><iframe srcdoc=x>">b</b>"#,
        #"<p style="color:#000">a</p><noscript><p style="color:#000">b</p></noscript>"#,
        #"<p style="color:#000">a</p><plaintext><b style="color:#000">b"#,
        #"<p style="color:#000">a</p><script>x</script>"#,
    ]

    /// N1 (round 2): the walk reads comments, bogus comments, doctypes, quoted values and raw text
    /// as the browser's tokenizer does, so the tags it darkens are the browser's tags.
    @Test func theWalkReadsMarkupAsTheBrowserDoes() {
        let t = text.cssHex
        // `<!-->` and `<!--->` end where they start: what follows is darkened.
        #expect(BodyDarkening.darkened(#"<p style="color:#000">a<!-->b<span style="color:#000">c</span><!--->d<i style="color:#000">e</i></p>"#)
            == #"<p style="color:\#(t)">a<!-->b<span style="color:\#(t)">c</span><!--->d<i style="color:\#(t)">e</i></p>"#)
        // A tag inside a bogus comment is no tag; a new style goes straight after the name.
        #expect(BodyDarkening.darkened(Self.hostileMarkup[0]) == Self.hostileMarkup[0])
        #expect(BodyDarkening.darkened(#"<i style="background:yellow">a<span x-->b</span></i>"#)
            == #"<i style="background:yellow;color:\#(PaletteColour.text.light.cssHex) !important">a<span style="color:inherit !important" x-->b</span></i>"#)
        // Outlook's conditional markup is read as the browser reads it, and darkened.
        #expect(BodyDarkening.darkened(Self.hostileMarkup[14]) == #"""
            <!--[if mso]><p style="color:#000">a</p><![endif]--><![if !supportLists]><span style="color:\#(t)">1.</span><![endif]>\#
            <?xml:namespace prefix = o ns = "urn:schemas-microsoft-com:office:office" /><o:p style="color:\#(t)">b</o:p>
            """#)
        // What the sanitiser leaves of the markup the walk can't follow is never darkened.
        let unfollowed = ["<svg", "<math", "<select", "<noscript", "<script", "<plaintext"]
        for html in Self.unfollowedMarkup + Self.unfollowedMarkup.map(HTMLSanitizer.sanitize)
            where unfollowed.contains(where: html.lowercased().contains) {
            #expect(BodyDarkening.darkened(html) == nil, "\(html.prefix(60))")
        }
    }

    /// I2 (round 2): a numeric reference is read with any number of digits, leading zeros and all,
    /// as the browser reads it, so `&#0000000047;&#0000000042;` opens a comment for darkening too.
    /// Of named references only the five a sanitiser writes are read; darkening changes no value
    /// holding any other, or an "&" the browser wouldn't read as a reference.
    @Test func characterReferencesAreReadAsTheBrowserReadsThem() {
        #expect(HTMLReferences.decoded("&#0000000047;&#0000000042;") == "/*")
        #expect(HTMLReferences.decoded("&#00000059;&#x000003B;&#x0000000000003b") == ";;;")
        #expect(HTMLReferences.decoded("&#128;&#x9F;&#129;") == "\u{20AC}\u{178}\u{81}")
        #expect(HTMLReferences.decoded("&#0;&#xD800;&#x110000;&#99999999999999999999;") == "\u{FFFD}\u{FFFD}\u{FFFD}\u{FFFD}")
        #expect(HTMLReferences.decoded("&foo;&ampx;&amp;x&lt&ltx") == "&foo;&ampx;&x<&ltx")
        #expect(HTMLReferences.isPlain("color:&#35;000;font-family:&quot;A&quot;&amp;&apos;&lt;&gt;&#x3B;"))
        for text in ["x:&eacute;", "x:&ast;", "a & b", "&#;", "&#x;", "&amp", "&foo;"] {
            #expect(!HTMLReferences.isPlain(text), "\(text)")
        }
        let image = "background-image:url(data:image/png;base64,AAAA)"
        let revival = #"<span style="background:#fff &#0000000047;&#0000000042;;\#(image);x:&#0000000042;&#0000000047;">t</span>"#
        let darkened = BodyDarkening.darkened(revival)
        #expect(darkened == nil || darkened == "<span>t</span>", "\(darkened ?? "nil")")
        #expect(BodyDarkening.darkened(#"<p style="color:#000;x:&eacute;">a</p>"#) == nil)
        #expect(BodyDarkening.darkened(#"<p style="font-family:&quot;Segoe UI&quot;;color:#000">a</p>"#)
            == #"<p style="font-family:&quot;Segoe UI&quot;;color:\#(text.cssHex)">a</p>"#)
    }

    /// N3 (round 2): a declaration the browser drops, its value invalid, hides no colour before
    /// it. One whose value darkening can't tell valid or not leaves the email in its own colours.
    @Test func aDeclarationTheBrowserDropsHidesNoColour() {
        let t = text.cssHex
        #expect(BodyDarkening.darkened(#"<p style="color:#000;color:junk">a</p>"#) == #"<p style="color:\#(t)">a</p>"#)
        #expect(BodyDarkening.darkened(#"<p style="color:#000 !important;color:junk !important">a</p>"#)
            == #"<p style="color:\#(t) !important">a</p>"#)
        #expect(BodyDarkening.darkened(#"<p style="color:#000;color:#12345">a</p>"#) == #"<p style="color:\#(t)">a</p>"#)
        #expect(BodyDarkening.darkened(#"<div style="background:#fff;background:junk">a</div>"#) == "<div>a</div>")
        #expect(BodyDarkening.darkened(#"<style>p{color:#000;color:junk}</style><p>a</p>"#) == #"<style>p{color:\#(t)}</style><p>a</p>"#)
        for unsure in ["color:var(--ink)", "color:color-mix(in srgb, #000, #111)", "background:#fff calc(1px + 1px)",
                       "-webkit-text-fill-color:env(x)", "background-color:oklch(0.2 0 0)"] {
            #expect(BodyDarkening.darkened(#"<p style="color:#000;\#(unsure)">a</p>"#) == nil, "\(unsure)")
            #expect(BodyDarkening.darkened(#"<style>p{\#(unsure)}</style><p>a</p>"#) == nil, "\(unsure)")
        }
    }

    /// Round 2: darkening checks what it wrote with a reader of its own, written apart from the
    /// walk. Read as the browser reads them, the tags, their names, every attribute but the colour
    /// ones, the text and the comments must be as they were, and what it can't read as the browser
    /// does doesn't pass. A rewrite that broke them, as the one before round 2 did N1's bodies,
    /// gives no darkened document.
    @Test func aRewriteThatBreaksTheMarkupIsCaught() {
        // The rewrite before round 2 put a new style just before ">", wherever it found one.
        func broken(_ html: String) -> String {
            html.replacing(/<([a-z]+)([^<>]*)>/) { "<\($0.1)\($0.2) style=\"color:inherit !important\">" }
        }
        for html in Self.hostileMarkup.prefix(3) {
            #expect(BodyDarkening.verified(html, rewritten: broken(html)) == nil, "\(html.prefix(40))")
        }
        let benign = #"<p style="color:#000">a <b>b</b></p>"#
        #expect(BodyDarkening.verified(benign, rewritten: broken(benign)) == broken(benign))

        let keeps = BodyDarkening.keepsMarkup
        #expect(keeps(#"<p>a</p>"#, #"<p style="color:#fff">a</p>"#))
        #expect(keeps(##"<td bgcolor="#fff" title=x>a</td>"##, #"<td title=x>a</td>"#))
        #expect(keeps(##"<font color="#000">a</font><body text="#000">"##, ##"<font color="#F2F2F4">a</font><body text="#F2F2F4">"##))
        #expect(keeps("<style>p{color:#000}</style>a", "<style>p{color:#fff}</style>a"))
        #expect(keeps("<p>a<!-->b<!--->c<!--d--!>e</p>", "<p>a<!-->b<!--->c<!--d--!>e</p>"))
        #expect(!keeps("<p>a</p>", "<p>b</p>"))
        #expect(!keeps("<p>a</p>", "<div>a</div>"))
        #expect(!keeps("<p title=x>a</p>", "<p>a</p>"))
        #expect(!keeps("<p title=x>a</p>", "<p title=y>a</p>"))
        #expect(!keeps("<p>a<!--x-->b</p>", "<p>a<!--y-->b</p>"))
        #expect(!keeps("<p>a</p>", "<p>a</p><i>"))
        #expect(!keeps("<p>a</p>", "<p>a</p></i>"))
        #expect(!keeps(##"<p color="#000">a</p>"##, "<p>a</p>"))
        #expect(!keeps("<style>p{}</style>a", "<style>p{}</style>b"))
        #expect(!keeps("<title>a</title>", "<title>b</title>"))
        for unfollowed in ["<svg></svg>", "<math></math>", "<script></script>", "<select></select>", "<noscript></noscript>", "<plaintext>",
                           "<iframe></iframe>", "<noembed></noembed>", "<noframes></noframes>", "<frameset></frameset>"] {
            #expect(!keeps(unfollowed, unfollowed), "\(unfollowed)")
        }
    }

    /// Round 2: the walk and the check that reads what darkening wrote are written apart, and read
    /// markup alike. Over invented fragments of what both must follow (comments, bogus comments,
    /// doctypes, raw text, quoted values, odd names), each finds the same start tags with the same
    /// attributes, the same end tags and the same style sheets, in the same order.
    @Test func theWalkAndTheCheckReadMarkupAlike() {
        let pieces = [
            "<", ">", "!", "-", "--", "/", "?", "\"", "'", "=", " ", "\n", "\t", "\u{0C}", "p", "s", "x", "A", "é", "[", "&", "#", ";",
            "<!--", "-->", "--!>", "<!-->", "<!--->", "</", "<p", "<b ", "<!", "<?", "<!DOCTYPE", "<![CDATA[", "]]>", "/>", "=\"",
            "<style>", "</style>", "</STYLE ", "<STYLE", "style", "<title>", "</title", "<textarea>", "</textarea>", "<xmp>", "</xmp>",
            "&quot;", "<td style=\"", "<span x",
        ]
        var seed: UInt64 = 0x9E37_79B9_7F4A_7C15
        func next(_ bound: Int) -> Int {
            seed = seed &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
            return Int((seed >> 33) % UInt64(bound))
        }
        var mismatches = 0
        for _ in 0..<20_000 {
            let html = (0...next(24)).map { _ in pieces[next(pieces.count)] }.joined()
            var walked: [String] = []
            _ = SanitisedHTML.rewrite(html, tag: { tag, _ in
                walked.append("start \(tag.name) \(tag.written.sorted { $0.key < $1.key })")
                return nil
            }, endTag: { walked.append("end \($0)") }, styleSheet: { sheet in
                if !sheet.isEmpty { walked.append("sheet \(sheet)") }
                return nil
            })
            var read: [String] = []
            for token in HTMLTokens.read(html) ?? [] {
                switch token {
                case .startTag(let name, let attributes):
                    let written = Dictionary(attributes.map { ($0.name, $0.value) }, uniquingKeysWith: { first, _ in first })
                    read.append("start \(name) \(written.sorted { $0.key < $1.key })")
                case .endTag(let name): read.append("end \(name)")
                case .styleText(let text): read.append("sheet \(text)")
                default: break
                }
            }
            if walked != read, mismatches < 5 {
                mismatches += 1
                Issue.record("\(html.debugDescription)\nwalk: \(walked)\ncheck: \(read)")
            }
        }
    }

    /// Round 2: the bodies darkening was made for are darkened still, not shown in their own
    /// colours. near-line-grey is darkened only under the lower luminance limit the report shows.
    @Test func fixturesThatWereDarkenedStillAre() throws {
        for name in ["gmail-reply", "apple-mail", "outlook-desktop", "outlook-web", "outlook-web-new", "highlight", "coloured-link",
                     "near-line-grey", "fixture-set-plain-email"] {
            let html = try BodyFixtures.stored(name)
            #expect(BodyDarkening.darkened(html) != nil, "\(name)")
            if try BodyFixtures.look(name) == .darkened {
                #expect(BodyDrawing(ofSanitisedHTML: html, in: .dark) == .darkened, "\(name)")
            }
        }
    }

    /// Round 2: an email the rule would darken that darkening can't read as the browser does is
    /// shown in its own colours, on the light page, as one that sets its own.
    @Test func anEmailThatCannotBeDarkenedShowsInItsOwnColours() {
        for html in [#"<p style="color:var(--ink)">Minutes attached.</p>"#, #"<p style="color:#000">a</p><svg></svg>"#] {
            #expect(BodyLookRule.look(ofSanitisedHTML: html) == .darkened)
            #expect(BodyDarkening.darkened(html) == nil)
            #expect(BodyDrawing(ofSanitisedHTML: html, in: .dark) == .ownColours)
            #expect(BodyDrawing(ofSanitisedHTML: html, in: .light) == .light)
            #expect(BodyPolicy.document(for: html, drawn: .darkened) == BodyPolicy.document(for: html, drawn: .ownColours))
        }
    }

    /// Round 3: a colour or background is judged by CSS's own rules, which go by code points and
    /// ASCII: ASCII case, ASCII hex digits, and CR LF, CR and FF read as LF. A value holding
    /// anything outside ASCII is one darkening can't be sure of.
    @Test func cssValuesAreReadByASCIIRules() {
        func validity(_ attribute: String) -> [CSSValidity] {
            CSS.declarations(attribute: attribute).map(CSSValues.validity)
        }
        #expect(validity("color:#ＦＦＦ") == [.unknown])
        #expect(validity("color:pin\u{212A}") == [.unknown])
        #expect(validity("background:#０００") == [.unknown])
        #expect(validity("background:#fff\u{A0}") == [.unknown])
        #expect(validity("color:#FFF;color:PINK") == [.valid, .valid])
        #expect(validity("background:#ffffff&#13;&#10;none;background:#ffffff&#13;none;background:#ffffff&#12;none")
            == [.valid, .valid, .valid])
        #expect(validity("color:light-dark(#fff&#11;,#fff)") == [.invalid])
        #expect(validity("color:rgb(0,0,0&#11;)") != [.valid])
        #expect(validity("background:url(a&#11;b)") != [.valid])

        // The same rules wherever darkening reads or writes a value.
        // (Held apart from `#expect`, whose expansion can't quote a quote with a combining mark.)
        let lessThan = "color:#fff<\u{338}"
        let quote = "color:#fff\"\u{301}"
        #expect(!BodyDarkening.isInert(lessThan))
        #expect(!BodyDarkening.isInert(quote))
        #expect(SanitisedHTML.editing("<p>", [("style", quote)]) == nil)
        #expect(Painted.browserLegacyColour("blac\u{212A}")?.cssHex == "#B0AC00")
        #expect(Painted.browserLegacyColour("#ＦＦＦ")?.cssHex == "#000000")
        #expect(LooseSelector.Element(name: "span", classes: "x\r\nhl", id: nil).classes == ["x", "hl"])
        #expect(LooseSelector.Element(name: "span", classes: "hl \u{301}x", id: nil).classes == ["hl", "\u{301}x"])
        // A sheet's rule whose prelude starts with a no-break space is a style rule the browser
        // drops, not an `@media` rule.
        #expect(CSS.outline(of: "\u{A0}@media all{p{color:red}}") == ["rule \u{A0}@media all"])
        // A style's leading no-break space is part of its first property's name, and stays.
        let nbsp = "<div style=\"\u{A0}color:#000;background:#fff\">a</div>"
        #expect(BodyDarkening.darkened(nbsp).map { Array($0.utf8) } == Array("<div style=\"\u{A0}color:#000\">a</div>".utf8))
        // "<ſvg" is text to the browser, not foreign content.
        #expect(BodyDarkening.darkened("<p style=\"color:#000\">a <\u{17F}vg b</p>") != nil)
    }

    /// Round 3: the check that reads what darkening wrote compares code points, as HTML does, not
    /// Swift's canonical equivalence: "é" is not "e" and a combining acute, nor U+037E ";".
    @Test func theCheckComparesCodePoints() {
        #expect(!HTMLTokens.keepsMarkup("<p>caf\u{E9}</p>", "<p>cafe\u{301}</p>"))
        #expect(!HTMLTokens.keepsMarkup(#"<p title="a;b">x</p>"#, "<p title=\"a\u{37E}b\">x</p>"))
        #expect(!HTMLTokens.keepsMarkup("<p \u{E9}=1 e\u{301}=2>x</p>", "<p \u{E9}=1>x</p>"))
        #expect(HTMLTokens.keepsMarkup("<p \u{E9}=1 \u{E9}=2>x</p>", "<p \u{E9}=1>x</p>"))
    }

    /// Round 3: an end tag closes an element of the same name in code points. `</xe\u{301}>`
    /// doesn't close `<xé>`, so the text after it is still on the highlight a rule paints `xé`.
    @Test func anEndTagClosesOnlyTheElementItNames() throws {
        let html = "<style>x\u{E9}{background:#ffff00}</style><p><x\u{E9}>a</xe\u{301}><b style=\"color:#000\">b</b></x\u{E9}></p>"
        let darkened = try #require(BodyDarkening.darkened(html))
        #expect(darkened.contains(#"<b style="color:inherit !important">b</b>"#), "\(darkened)")
    }

    /// Round 3: a CSS-wide keyword is darkened only where darkening reads what it comes to as the
    /// browser does. `revert` and `revert-layer` go back to WebKit's own style sheet (a link's
    /// blue, #0000EE, on the dark page), and `inherit`, `initial` and `unset` on a background, and
    /// a background in the text's colour, aren't followed; each is shown in its own colours.
    @Test func cssWideKeywordsAreDarkenedOnlyWhereTheirResultIsKnown() {
        let link = #"<p><a href="https://example.test/" style="color:revert">the plan</a></p>"#
        #expect(BodyLookRule.look(ofSanitisedHTML: link) == .darkened)
        #expect(BodyDarkening.darkened(link) == nil)
        #expect(BodyDrawing(ofSanitisedHTML: link, in: .dark) == .ownColours)
        for keyword in ["revert", "revert-layer", "REVERT"] {
            for property in ["color", "-webkit-text-fill-color", "background", "background-color", "background-image"] {
                #expect(BodyDarkening.darkened(#"<p style="\#(property):\#(keyword)">a</p>"#) == nil, "\(property):\(keyword)")
                #expect(BodyDarkening.darkened(#"<style>a{\#(property):\#(keyword)}</style><p><a href="https://example.test/">a</a></p>"#) == nil,
                        "\(property):\(keyword) in a sheet")
            }
        }
        for unsure in ["background-color:inherit", "background-color:initial", "background-color:unset", "background:inherit",
                       "background-image:inherit", "background-color:currentcolor", "background:currentColor",
                       "background-color:light-dark(currentcolor,#fff)"] {
            #expect(BodyDarkening.darkened(##"<td bgcolor="#ffff00" style="\##(unsure)">a</td>"##) == nil, "\(unsure)")
        }
        // What darkening does follow: `inherit`, `initial` and `unset` on the colours, and a
        // background or background image set back to none.
        for known in ["color:inherit", "color:initial", "color:unset", "-webkit-text-fill-color:inherit", "-webkit-text-fill-color:initial",
                      "-webkit-text-fill-color:unset", "background:initial", "background:unset", "background-image:initial",
                      "background-image:unset", "color:currentcolor"] {
            #expect(BodyDarkening.darkened(#"<p style="\#(known)">a</p>"#) != nil, "\(known)")
        }
    }

    /// Round 3: the last body darkened is remembered by its bytes. U+226E and "<" with a combining
    /// U+0338 are one string to Swift's `==`, but not to the browser.
    @Test func theLastBodyIsRememberedByItsBytes() throws {
        let composed = "<p style=\"color:#000\">a \u{226E} b</p>"
        let decomposed = "<p style=\"color:#000\">a <\u{338} b</p>"
        #expect(composed == decomposed)
        let expected = Array("<p style=\"color:\(text.cssHex)\">a <\u{338} b</p>".utf8)
        for _ in 0..<20 {
            _ = BodyDarkening.darkened(composed)
            #expect(try #require(BodyDarkening.darkened(decomposed)).utf8.elementsEqual(expected))
        }
    }

    /// Round 3: a template that attaches a declarative shadow root draws its content in a tree the
    /// darkening style sheet doesn't reach, so its links would keep WebKit's blue. Such an email is
    /// shown in its own colours; a plain template is darkened as before.
    @Test func aDeclarativeShadowRootIsShownInItsOwnColours() {
        for template in [#"<template shadowrootmode="open">"#, #"<template shadowrootmode="closed">"#, "<TEMPLATE ShadowRootMode=open>",
                         #"<template shadowroot="open">"#, "<template SHADOWROOT=closed>", #"<template x shadowrootmode="">"#] {
            let html = template + #"<p><a href="https://example.test/">the plan</a></p></template><p style="color:#000">Minutes</p>"#
            #expect(BodyLookRule.look(ofSanitisedHTML: html) == .darkened)
            #expect(BodyDarkening.darkened(html) == nil, "\(template)")
            #expect(BodyDrawing(ofSanitisedHTML: html, in: .dark) == .ownColours, "\(template)")
        }
        #expect(BodyDarkening.darkened(#"<template><p>a</p></template><p style="color:#000">b</p>"#) != nil)
    }

    /// Round 4, ruling A: darkening models how `color`, `-webkit-text-fill-color`,
    /// `background-color`, `background` and `background-image` colour text and boxes. Every other
    /// property through which WebKit decides the colour of text or of a box's background, `all`
    /// first, leaves the email in its own colours, whatever its value, in a style or a sheet, on an
    /// image too. So do the routes to a colour in a sheet that darkening doesn't read: keyframes,
    /// starting styles and nested rules (probe). This list is the test's own.
    @Test func whatDarkeningDoesNotModelShowsTheEmailInItsOwnColours() {
        let unmodelled = [
            "all:revert", "all:revert-layer", "all:initial", "all:inherit", "all:unset", "all:junk", "ALL:REVERT",
            "-webkit-text-stroke:1px #000", "-webkit-text-stroke-color:#000", "stroke-color:#000", "text-shadow:0 0 0 #000",
            "box-shadow:inset 0 0 0 1000px #fff", "-webkit-box-shadow:0 0 0 1000px #fff", "background-clip:text",
            "-webkit-background-clip:text", "background-blend-mode:difference", "mix-blend-mode:difference", "opacity:0.4",
            "-webkit-opacity:0.4", "filter:invert(1)", "-webkit-filter:invert(1)", "backdrop-filter:invert(1)",
            "-webkit-backdrop-filter:invert(1)", "-apple-color-filter:apple-invert-lightness()", "appearance:button",
            "-webkit-appearance:button", "mask-image:linear-gradient(transparent,#000)", "-webkit-mask-image:linear-gradient(transparent,#000)",
            "mask:none", "-webkit-mask:none", "-webkit-mask-box-image:none", "-webkit-box-reflect:below",
            "background:#ffff00 text", "background:#ffff00 -webkit-text", "background:#ffff00 border-area", "background:#fff border-area",
            "border-image:linear-gradient(#fff,#fff) 1 fill", "-webkit-border-image:linear-gradient(#fff,#fff) 1",
            "border-image-source:linear-gradient(#fff,#fff)", "border-image-slice:1 fill", "mask-border-source:linear-gradient(#fff,#fff)",
        ]
        var bodies: [String] = []
        for declaration in unmodelled {
            bodies.append(#"<p>Due <span style="color:#000;\#(declaration)">Friday</span>.</p>"#)
            bodies.append(#"<style>span.x{\#(declaration)}</style><p>Due <span class="x" style="color:#000">Friday</span>.</p>"#)
        }
        bodies += [
            #"<p style="color:#000">Due <img src="https://images.example.test/a.png" alt="" style="box-shadow:0 0 0 1000px #fff"> Friday.</p>"#,
            #"<style>@keyframes fade{from{color:#000}to{color:#000}} p{animation:fade 100s}</style><p>Minutes attached.</p>"#,
            #"<style>@media all{@-webkit-keyframes fade{from{color:#000}}} p{-webkit-animation:fade 100s}</style><p>Minutes attached.</p>"#,
            #"<style>@starting-style{p{color:#000}} p{transition:color 100s}</style><p>Minutes attached.</p>"#,
            #"<style>p{& span{color:#000}}</style><p>Due <span>Friday</span>.</p>"#,
            #"<style>p{span{color:#000}}</style><p>Due <span>Friday</span>.</p>"#,
            #"<style>p{@media all{color:#000}}</style><p>Minutes attached.</p>"#,
        ]
        for html in bodies {
            #expect(BodyLookRule.look(ofSanitisedHTML: html) == .darkened, "\(html)")
            #expect(BodyDarkening.darkened(html) == nil, "\(html)")
            #expect(BodyDrawing(ofSanitisedHTML: html, in: .dark) == .ownColours, "\(html)")
        }
        // What darkening models, and what colours neither text nor a box's background: a
        // decoration's line or mark, an outline, a border, a caret, SVG's paint, a stroke in the
        // text's own colour, an animation with no keyframes. Each is darkened as before.
        let darkenedStill = [
            "text-decoration:underline", "text-decoration:underline #000", "text-decoration-color:#000", "text-emphasis-color:#000",
            "-webkit-text-stroke-width:1px", "stroke-width:1px", "paint-order:stroke", "caret-color:#000", "outline:1px solid #000",
            "border:1px solid #000", "fill:#000", "stroke:#000", "animation-name:fade", "transition:color 1s", "color-scheme:light",
            "-webkit-text-fill-color:#000", "background:#fff padding-box", "background-color:#fff", "background-image:none",
        ]
        for declaration in darkenedStill {
            let html = #"<p>Due <span style="color:#000;\#(declaration)">Friday</span>.</p>"#
            #expect(BodyDarkening.darkened(html)?.contains("color:\(text.cssHex)") == true, "\(declaration)")
        }
    }

    /// Round 4, ruling B: WebKit decodes an escape before it decides what a name is, so `u\rl(`
    /// starts a URL, and a comment the walk would read is part of it (probe). Darkening doesn't
    /// decode names that way: a backslash anywhere in CSS but inside a quoted string, in a style
    /// (its references decoded first) or in a sheet, a comment's included, leaves the email in its
    /// own colours. One inside a string, as Outlook writes a font's name, is darkened as before.
    /// Round 5, ruling B2: so is a hex escape of a character outside ASCII (`aWideHexEscapeIsReadAsCSSReadsIt`);
    /// any other, of an ASCII character, below U+0080, past U+10FFFF or of a surrogate, before a
    /// newline or at the end, still leaves the email in its own colours.
    @Test func anEscapeOutsideAStringShowsTheEmailInItsOwnColours() throws {
        let outside = [
            #"<p style="\63 olor:#000">Minutes attached.</p>"#,
            #"<p style="color:#000;x:a\;b">Minutes attached.</p>"#,
            #"<p style="color:#000;x:a&#92;b">Minutes attached.</p>"#,
            #"<p>Due <span style="color:#000;background-image:url(https://images.example.test/a\(1\).png)">Friday</span>.</p>"#,
            #"<style>sp\61 n{color:#000}</style><p><span>Minutes attached.</span></p>"#,
            #"<style>/* \ */ p{color:#000}</style><p>Minutes attached.</p>"#,
            #"<style>/* \F0B7 */ p{color:#000}</style><p>Minutes attached.</p>"#,
            #"<p style="color:#000;x:\7F">Minutes attached.</p>"#,
            #"<p style="color:#000;x:\0">Minutes attached.</p>"#,
            #"<p style="color:#000;x:\000041">Minutes attached.</p>"#,
            #"<p style="color:#000;x:\110000">Minutes attached.</p>"#,
            #"<p style="color:#000;x:\D800">Minutes attached.</p>"#,
            #"<p style="color:#000;x:\DFFF url(a)">Minutes attached.</p>"#,
            #"<p style="color:#000;x:\F0B7Z">Minutes attached.</p>"#.replacing("Z", with: "\\"),
            "<style>p{x:a\\\nb;color:#000}</style><p>Minutes attached.</p>",
            #"<style>p{color:#000}\</style><p>Minutes attached.</p>"#,
            #"<p style="color:#000;x:\">Minutes attached.</p>"#,
        ]
        for html in outside {
            #expect(BodyLookRule.look(ofSanitisedHTML: html) == .darkened, "\(html)")
            #expect(BodyDarkening.darkened(html) == nil, "\(html)")
            #expect(BodyDrawing(ofSanitisedHTML: html, in: .dark) == .ownColours, "\(html)")
        }

        let t = text.cssHex
        #expect(BodyDarkening.darkened(#"<style>@font-face{font-family:\5B8B\4F53} p{color:#000}</style><p>a</p>"#)
            == #"<style>@font-face{font-family:\5B8B\4F53} p{color:\#(t)}</style><p>a</p>"#)
        #expect(BodyDarkening.darkened(#"<p style="font-family:&quot;\5B8B\4F53&quot;,sans-serif;color:#000">a</p>"#)
            == #"<p style="font-family:&quot;\5B8B\4F53&quot;,sans-serif;color:\#(t)">a</p>"#)
        #expect(BodyDarkening.darkened(#"<p style="content:'\'';color:#000">a</p>"#) == #"<p style="content:'\'';color:\#(t)">a</p>"#)
        #expect(BodyDarkening.darkened(#"<style>@font-face{font-family:"\@\5B8B\4F53"} p{font-family:"\5B8B\4F53";color:#000}</style><p>a</p>"#)
            == #"<style>@font-face{font-family:"\@\5B8B\4F53"} p{font-family:"\5B8B\4F53";color:\#(t)}</style><p>a</p>"#)
        // Outlook's own shape, with a font's name escaped inside its quotes, in the sheet and inline.
        let outlook = try BodyFixtures.stored("outlook-desktop")
            .replacing(#"font-family:"Aptos",sans-serif;"#, with: #"font-family:"\5B8B\4F53",sans-serif;"#)
            .replacing("font-family:&quot;Calibri&quot;", with: #"font-family:&quot;\5B8B\4F53&quot;"#)
        #expect(outlook.contains(#"{margin:0cm;"#) && outlook.components(separatedBy: #"\5B8B\4F53"#).count == 5)
        #expect(BodyDarkening.darkened(outlook) != nil)
        #expect(BodyDrawing(ofSanitisedHTML: outlook, in: .dark) == .darkened)
    }

    /// Round 4: a URL starts where WebKit's tokenizer starts a token, after a string, a URL, a
    /// comment, `<!--`, `-->` or a delimiter, and not inside a name, a number, a hash or an
    /// at-keyword (probe). The colour after it is darkened where WebKit applies it, and kept where
    /// WebKit reads it as part of a comment.
    @Test func aURLStartsWhereWebKitStartsAToken() {
        let t = text.cssHex
        for before in ["&quot;a&quot;", "url(a)", "<!--", "&lt;!--", "+", "/**/", "-->", "--&gt;", " "] {
            let html = #"<p style="x:\#(before)url(/*);color:#000;y:*/)">a</p>"#
            #expect(BodyDarkening.darkened(html) == #"<p style="x:\#(before)url(/*);color:\#(t);y:*/)">a</p>"#, "\(before)")
        }
        for before in ["#", "@", "-", "<!---", "a", "1"] {
            let html = #"<p style="x:\#(before)url(/*);color:#000;y:*/)">a</p>"#
            #expect(BodyDarkening.darkened(html) == html, "\(before)")
        }
    }

    /// Round 5, ruling B2: a hex escape of a character outside ASCII is read as CSS reads it, the
    /// one whitespace after its digits taken with it. It can't spell `url(`, a comment, a quote or
    /// a mark, and it goes on a name, so `\F0B7 url(` is no URL but a function named "\u{F0B7}url",
    /// and the comment in it hides the colour; with two spaces, the second ends the name and a URL
    /// starts (probe). Outlook writes such escapes unquoted in its list definitions and font names.
    @Test func aWideHexEscapeIsReadAsCSSReadsIt() {
        let t = text.cssHex
        for html in [
            #"<p style="x:\F0B7 url(x/*);color:#000;y:*/)">a</p>"#,
            #"<p style="x:\F0B7url(x/*);color:#000;y:*/)">a</p>"#,
            #"<p style="x:\F0B7&#10;url(x/*);color:#000;y:*/)">a</p>"#,
            #"<style>p{x:\F0B7 url(x/*);color:#000;y:*/)}</style><p>a</p>"#,
            #"<style>p{x:\F0B7url(x/*);color:#000;y:*/)}</style><p>a</p>"#,
        ] {
            #expect(BodyDarkening.darkened(html) == html, "\(html)")
        }
        #expect(BodyDarkening.darkened(#"<p style="x:\F0B7  url(x/*);color:#000;y:*/)">a</p>"#)
            == #"<p style="x:\F0B7  url(x/*);color:\#(t);y:*/)">a</p>"#)
        #expect(BodyDarkening.darkened(#"<style>p{x:\F0B7  url(x/*);color:#000;y:*/)}</style><p>a</p>"#)
            == #"<style>p{x:\F0B7  url(x/*);color:\#(t);y:*/)}</style><p>a</p>"#)
        #expect(BodyDarkening.darkened(#"<p style="x:\F0B7 ;color:#000">a</p>"#) == #"<p style="x:\F0B7 ;color:\#(t)">a</p>"#)
        #expect(BodyDarkening.darkened(#"<p style="font-family:\5B8B\4F53;color:#000">a</p>"#)
            == #"<p style="font-family:\5B8B\4F53;color:\#(t)">a</p>"#)
        #expect(BodyDarkening.darkened(#"<p style="x:\10FFFF;color:#000">a</p>"#) == #"<p style="x:\10FFFF;color:\#(t)">a</p>"#)
        #expect(BodyDarkening.darkened(#"<p style="x:\80;color:#000">a</p>"#) == #"<p style="x:\80;color:\#(t)">a</p>"#)
        // In a colour it is still a colour darkening can't read.
        #expect(BodyDarkening.darkened(#"<p style="color:\FF10 000">a</p>"#) == nil)
    }

    /// Round 5, ruling B2: Outlook desktop's bulleted lists. Its sheet defines each list with
    /// `@list`, the bullet an escape outside quotes (`\F0B7`, `\F0A7`, `\F0D8`), which WebKit drops
    /// with the at-rule; it leaves a one-word font's name unquoted, escaped where it isn't ASCII.
    /// The message is darkened, and so is an Apple Mail reply quoting it.
    @Test func outlooksBulletedListsAreDarkened() throws {
        let raw = try BodyFixtures.raw("outlook-desktop")
            .replacing("@font-face\n\t{font-family:Aptos;}", with: "@font-face\n\t{font-family:Aptos;}\n@font-face\n\t{font-family:\\5B8B\\4F53;}")
            .replacing("div.WordSection1\n\t{page:WordSection1;}\n", with: Self.outlookLists)
            .replacing("<p class=MsoNormal><span style='font-size:11.0pt'>Marko<o:p></o:p></span></p>",
                       with: Self.outlookBullets + "<p class=MsoNormal><span style='font-size:11.0pt'>Marko<o:p></o:p></span></p>")
        for escape in [#"\F0B7"#, #"\F0A7"#, #"\F0D8"#, #"font-family:\5B8B\4F53;"#, "supportLists"] {
            #expect(raw.contains(escape), "\(escape)")
        }
        let outlook = HTMLSanitizer.sanitize(raw)
        #expect(outlook.contains(#"\F0B7"#) && outlook.contains("Keep the old servers running"))
        #expect(BodyLookRule.look(ofSanitisedHTML: outlook) == .darkened)
        #expect(BodyDarkening.darkened(outlook) != nil)
        #expect(BodyDrawing(ofSanitisedHTML: outlook, in: .dark) == .darkened)

        // The reply quotes Outlook's sheet and its section, as Apple Mail does.
        let style = String(raw[try #require(raw.firstRange(of: "<style>")).lowerBound..<(try #require(raw.firstRange(of: "</style>"))).upperBound])
        let content = String(raw[try #require(raw.firstRange(of: "<div class=WordSection1>")).lowerBound..<(try #require(raw.firstRange(of: "</body>"))).lowerBound])
        let reply = HTMLSanitizer.sanitize(#"<html><head><meta http-equiv="content-type" content="text/html; charset=utf-8"></head>"#
            + #"<body style="overflow-wrap: break-word; -webkit-nbsp-mode: space; line-break: after-white-space;">Thanks, will do.<div><br>"#
            + #"<blockquote type="cite"><div>On 29 Nov 2026, at 18:40, Marko &lt;marko@example.test&gt; wrote:</div>"#
            + #"<br class="Apple-interchange-newline"><div>"# + style + content + "</div></blockquote></div><br></body></html>")
        #expect(reply.contains(#"\F0D8"#) && reply.contains("Keep the old servers running") && reply.contains("Thanks, will do."))
        #expect(BodyLookRule.look(ofSanitisedHTML: reply) == .darkened)
        #expect(BodyDarkening.darkened(reply) != nil)
        #expect(BodyDrawing(ofSanitisedHTML: reply, in: .dark) == .darkened)
    }

    /// Outlook desktop's list definitions, as it writes them in its sheet, and its list paragraph style.
    static let outlookLists = """
        p.MsoListParagraph, li.MsoListParagraph, div.MsoListParagraph
        \t{mso-style-priority:34;
        \tmargin-top:0cm;
        \tmargin-right:0cm;
        \tmargin-bottom:0cm;
        \tmargin-left:36.0pt;
        \tfont-size:12.0pt;
        \tfont-family:"Aptos",sans-serif;}
        div.WordSection1
        \t{page:WordSection1;}
        /* List Definitions */
        @list l0
        \t{mso-list-id:1029337165;
        \tmso-list-type:hybrid;
        \tmso-list-template-ids:-1452290640 134807553 134807555 134807557 134807553 134807555 134807557 134807553 134807555 134807557;}
        @list l0:level1
        \t{mso-level-number-format:bullet;
        \tmso-level-text:\\F0B7;
        \tmso-level-tab-stop:none;
        \tmso-level-number-position:left;
        \ttext-indent:-18.0pt;
        \tfont-family:Symbol;}
        @list l0:level2
        \t{mso-level-number-format:bullet;
        \tmso-level-text:o;
        \tmso-level-tab-stop:none;
        \tmso-level-number-position:left;
        \ttext-indent:-18.0pt;
        \tfont-family:"Courier New";}
        @list l0:level3
        \t{mso-level-number-format:bullet;
        \tmso-level-text:\\F0A7;
        \tmso-level-tab-stop:none;
        \tmso-level-number-position:left;
        \ttext-indent:-18.0pt;
        \tfont-family:Wingdings;}
        @list l0:level4
        \t{mso-level-number-format:bullet;
        \tmso-level-text:\\F0D8;
        \tmso-level-tab-stop:none;
        \tmso-level-number-position:left;
        \ttext-indent:-18.0pt;
        \tfont-family:Wingdings;}
        ol
        \t{margin-bottom:0cm;}
        ul
        \t{margin-bottom:0cm;}

        """

    /// Two bulleted paragraphs as Outlook desktop writes them, the bullet in markup older readers show.
    static let outlookBullets = "<p class=MsoListParagraph style='text-indent:-18.0pt;mso-list:l0 level1 lfo1'><![if !supportLists]>"
        + "<span style='font-size:11.0pt;font-family:Symbol'><span style='mso-list:Ignore'>\u{B7}<span style='font:7.0pt \"Times New Roman\"'>"
        + "&nbsp;&nbsp;&nbsp;&nbsp;&nbsp;&nbsp;&nbsp; </span></span></span><![endif]><span style='font-size:11.0pt'>Keep the old servers running"
        + "<o:p></o:p></span></p><p class=MsoListParagraph style='margin-left:108.0pt;text-indent:-18.0pt;mso-list:l0 level3 lfo1'>"
        + "<![if !supportLists]><span style='font-size:11.0pt;font-family:Wingdings'><span style='mso-list:Ignore'>\u{A7}"
        + "<span style='font:7.0pt \"Times New Roman\"'>&nbsp; </span></span></span><![endif]><span style='font-size:11.0pt'>Until Monday noon"
        + "<o:p></o:p></span></p>"

    /// Round 5, ruling A2: WebKit paints no background for an element laid out as its contents
    /// alone (`display:contents`, as a `slot` is by default), nor for a hidden one, though a child
    /// can show its text again (`visibility:visible`). The walk would keep that text dark for a
    /// highlight that isn't there (probe: #1D1D1F on #1C1C1E). So those leave the email in its own
    /// colours, as does a value of either the walk can't read. Hiding text stays darkened: a
    /// hidden, collapsed or inherited visibility, no display, no content shown, or full opacity or
    /// none, as preheaders are written.
    @Test func aHighlightWebKitDoesNotPaintShowsTheEmailInItsOwnColours() {
        let slot = HTMLSanitizer.sanitize(#"<p>Due <slot style="background:#ffff00">Friday</slot>.</p>"#)
        #expect(slot.contains("<slot "), "the sanitiser keeps a slot")
        let fallsBack = [
            #"<p>Due <span style="display:contents;background:#ffff00">Friday</span>.</p>"#,
            #"<p>Due <span style="DISPLAY:Contents !important;background:#ffff00">Friday</span>.</p>"#,
            #"<p>Due <span style="display:/**/contents;background:#ffff00">Friday</span>.</p>"#,
            #"<p>Due <span style="display:var(--d);background:#ffff00">Friday</span>.</p>"#,
            #"<style>span.x{display:contents}</style><p>Due <span class="x" style="background:#ffff00">Friday</span>.</p>"#,
            #"<p>Due <mark style="display:contents">Friday</mark>.</p>"#,
            slot,
            #"<style>b{visibility:visible}</style><p>Due <span style="visibility:hidden;background:#ffff00"><b>Friday</b></span>.</p>"#,
        ] + ["visible", "VISIBLE", "visible !important", "initial", "revert", "revert-layer", "junk", "var(--v)", "hidden visible"].map {
            #"<p>Due <span style="visibility:hidden;background:#ffff00"><b style="visibility:\#($0)">Friday</b></span>.</p>"#
        } + ["0.4", "40%", "var(--o)"].map { #"<p>Due <span style="opacity:\#($0)">Friday</span>.</p>"# }
        for html in fallsBack {
            #expect(BodyLookRule.look(ofSanitisedHTML: html) == .darkened, "\(html)")
            #expect(BodyDarkening.darkened(html) == nil, "\(html)")
            #expect(BodyDrawing(ofSanitisedHTML: html, in: .dark) == .ownColours, "\(html)")
        }

        let t = text.cssHex
        let hides = [
            "visibility:hidden", "visibility:collapse", "visibility:inherit", "visibility:unset", "VISIBILITY:Hidden !important",
            "visibility:/**/hidden", "display:none", "display:block", "display:inline-block", "display:table-column", "display:none !important",
            "content-visibility:hidden", "content-visibility:auto", "clip-path:inset(0)", "isolation:isolate", "opacity:0", "opacity:0%",
            "opacity:0.0", "opacity:1", "opacity:100%", "opacity:initial", "opacity:inherit", "-webkit-opacity:0",
        ]
        for declaration in hides {
            let html = #"<p style="color:#000">Due <span style="\#(declaration)">Friday</span>.</p>"#
            #expect(BodyDarkening.darkened(html)?.contains("color:\(t)") == true, "\(declaration)")
        }
        // Preheaders, as newsletters and receipts hide them.
        let preheaders = [
            #"<span style="display:none;font-size:0px;line-height:0px;max-height:0px;max-width:0px;opacity:0;overflow:hidden;visibility:hidden;mso-hide:all;">Your order is on its way</span>"#,
            #"<div style="display:none;max-height:0px;overflow:hidden;">Your order is on its way</div>"#,
            #"<span style="color:transparent;display:none;height:0;max-height:0;max-width:0;opacity:0;overflow:hidden;mso-hide:all;visibility:hidden;width:0">Your order is on its way</span>"#,
            #"<div style="display:none;font-size:1px;color:#ffffff;line-height:1px;max-height:0px;max-width:0px;opacity:0;overflow:hidden;">Your order is on its way</div>"#,
            #"<style>.preheader{display:none!important;visibility:hidden;mso-hide:all;font-size:1px;line-height:1px;max-height:0;max-width:0;opacity:0;overflow:hidden}</style><span class="preheader">Your order is on its way</span>"#,
        ]
        for preheader in preheaders {
            let html = preheader + #"<p style="color:#222222">Order 4471 left the depot this morning.</p>"#
            #expect(BodyLookRule.look(ofSanitisedHTML: html) == .darkened, "\(preheader)")
            #expect(BodyDarkening.darkened(html)?.contains("color:\(t)") == true, "\(preheader)")
        }
    }

    /// Final review, I1: WebKit paints an inline's background behind its own lines alone, so a
    /// block inside a highlight an inline paints sits on the page, its text in the dark colour that
    /// reads on the highlight (probe: #1D1D1F on #1C1C1E). Such an email is shown in its own
    /// colours. Inline content on a highlight still darkens, and so does a block that holds one, an
    /// element whose style lays it out inline or hides it, an image, and Outlook's empty `o:p`.
    @Test func aBlockInsideAnInlineHighlightShowsTheEmailInItsOwnColours() {
        for html in Self.hostileHighlightsShownInOwnColours + Self.hostileHighlightsShownInOwnColours.map(HTMLSanitizer.sanitize) {
            #expect(BodyLookRule.look(ofSanitisedHTML: html) == .darkened, "\(html)")
            #expect(BodyDarkening.darkened(html) == nil, "\(html)")
            #expect(BodyDrawing(ofSanitisedHTML: html, in: .dark) == .ownColours, "\(html)")
        }
        for html in Self.highlightsThatStillDarken + Self.highlightsThatStillDarken.map(HTMLSanitizer.sanitize) {
            #expect(BodyLookRule.look(ofSanitisedHTML: html) == .darkened, "\(html)")
            #expect(BodyDarkening.darkened(html) != nil, "\(html)")
        }
    }

    /// The final review's stray end tag (RF-DM-4): `</p>` with no paragraph open closes nothing,
    /// since the `div` closed it. A block after it opens inside the highlight, which keeps the email
    /// in its own colours (I1); an inline after it sits on the highlight, and its grey is made to
    /// read there.
    @Test func aStrayEndTagClosesNothing() throws {
        let block = #"<p><div><span style="background-color:rgb(255,255,0)">see</p><div>Friday</div></span></div>"#
        #expect(BodyDarkening.darkened(block) == nil)
        #expect(BodyDarkening.darkened(HTMLSanitizer.sanitize(block)) == nil)
        let inline = #"<p><div><span style="background-color:rgb(255,255,0)">see</p><i style="color:#dddddd">Friday</i></span></div>"#
        let darkened = try #require(BodyDarkening.darkened(inline))
        let shown = BodyDarkening.readable(try #require(RGBA(css: "#dddddd")), on: try #require(RGBA(css: "rgb(255,255,0)")))
        #expect(darkened.contains(#"<i style="color:\#(shown.cssHex) !important">"#), "\(darkened)")
    }

    /// RF-DM-4: each element's colours come from the elements HTML opens it in. A paragraph closes
    /// the highlighted one before it, so the grey text in it sits on the page and keeps its colour.
    /// Markup whose elements HTML closes for it still darkens.
    @Test func darkeningFollowsTheElementsHTMLOpens() throws {
        let paragraphs = #"<p style="background-color:#ffff00">Due<p><span style="color:#dddddd">Friday</span>"#
        let darkened = try #require(BodyDarkening.darkened(paragraphs))
        #expect(darkened.contains(#"<span style="color:#dddddd">"#), "\(darkened)")
        for html in Self.markupHTMLCloses + Self.markupHTMLCloses.map(HTMLSanitizer.sanitize) {
            #expect(BodyDarkening.darkened(html) != nil, "\(html)")
        }
    }

    /// RF-DM-4: where HTML would move an element or open one again, darkening can't tell what it
    /// sits on, and the email is shown in its own colours.
    @Test func markupHTMLRebuildsShowsTheEmailInItsOwnColours() {
        for html in HTMLTreeShapeTests.notFollowed {
            #expect(BodyDarkening.darkened(html) == nil, "\(html)")
        }
    }

    /// RF-DM-4: the table body and row HTML opens where none is written carry the table's
    /// highlight, so text in the cells is made to read on it. Where a sender's rule may pick one, it
    /// is darkened as a bare tag, which on a highlight would need a colour no tag can hold: the
    /// email keeps its own colours. On the page, a bare tag needs nothing.
    @Test func elementsHTMLOpensForATableTakeItsColours() throws {
        let highlight = #"<table style="background-color:#ffff00"><tr><td><span style="color:#dddddd">Due</span></td></tr></table>"#
        let darkened = try #require(BodyDarkening.darkened(highlight))
        let shown = BodyDarkening.readable(try #require(RGBA(css: "#dddddd")), on: try #require(RGBA(css: "#ffff00")))
        #expect(darkened.contains(#"<span style="color:\#(shown.cssHex) !important">"#), "\(darkened)")
        let picked = "<style>tbody{margin:0}</style>"
        #expect(BodyDarkening.darkened(picked + #"<table style="background-color:#ffff00"><tr><td>Due</td></tr></table>"#) == nil)
        #expect(BodyDarkening.darkened(picked + "<table><tr><td>Due</td></tr></table>") != nil)
    }

    static let markupHTMLCloses = [
        "<p>Due<p>Friday",
        "<p>Due<div>Friday</div>",
        "<div>Due</p>Friday</div>",
        "<ul><li>Due<li>Friday</ul>",
        "<h1>Due<h2>Friday</h2>",
        "<table><tr><td>Due<td>Friday<tr><td>Rooms</table>",
        "<table><tr><td><b>Due</td><td>Friday</td></tr></table>",
        "<div>Due</body></html><div>Unsubscribe</div>",
    ]

    /// Round 4, ruling C: the browser reads a style attribute's newlines in two steps. HTML reads
    /// CR LF and a lone CR as LF before it decodes any reference; CSS then reads CR LF, CR and FF as
    /// LF. A raw CR then `&#10;` is two LFs, which end a string; `&#13;` then a raw LF is one.
    @Test func newlinesAreReadInTheBrowsersOrder() {
        #expect(HTMLReferences.decoded("a\r&#10;b").unicodeScalars.elementsEqual("a\n\nb".unicodeScalars))
        #expect(HTMLReferences.decoded("a\r\nb").unicodeScalars.elementsEqual("a\nb".unicodeScalars))
        #expect(HTMLReferences.decoded("a\rb").unicodeScalars.elementsEqual("a\nb".unicodeScalars))
        #expect(HTMLReferences.decoded("a&#13;\nb").unicodeScalars.elementsEqual("a\r\nb".unicodeScalars))
        #expect(CSS.declarations(attribute: "x:'\\\r&#10;;color:#000;y:'").map(\.property) == ["x", "color", "y"])
        #expect(CSS.declarations(attribute: "x:'\\\r\n;color:#000;y:'").map(\.property) == ["x"])
        #expect(CSS.declarations(attribute: "x:'\\&#13;\n;color:#000;y:'").map(\.property) == ["x"])
        let t = text.cssHex
        #expect(BodyDarkening.darkened("<p style=\"x:'\\\r&#10;;color:#000;y:'\">a</p>")
            .map { Array($0.utf8) } == Array("<p style=\"x:'\\\r&#10;;color:\(t);y:'\">a</p>".utf8))
    }

    /// Round 4, ruling E: WebKit draws a form control in colours of its own style sheet, black on
    /// white or on silver, and an open dialog black on white (probe), whatever darkening writes
    /// round them. The sanitiser keeps every one of them, so a body that holds one is shown in its
    /// own colours.
    @Test func aFormControlOrADialogShowsTheEmailInItsOwnColours() {
        let controls = ["input", "textarea", "button", "select", "option", "optgroup", "datalist", "output", "meter", "progress", "fieldset",
                        "legend", "dialog"]
        for name in controls {
            let html = HTMLSanitizer.sanitize(#"<p style="color:#000">Your answer: <\#(name) id="answer" style="background:transparent">yes</\#(name)></p>"#)
            #expect(html.contains("<\(name) id="), "the sanitiser keeps \(name): \(html)")
            #expect(BodyLookRule.look(ofSanitisedHTML: html) == .darkened, "\(name)")
            #expect(BodyDarkening.darkened(html) == nil, "\(name)")
            #expect(BodyDrawing(ofSanitisedHTML: html, in: .dark) == .ownColours, "\(name)")
            // Its name in any ASCII case, as the tokenizer reads it.
            #expect(BodyDarkening.darkened(html.replacing("<\(name) ", with: "<\(name.uppercased()) ")) == nil, "\(name)")
        }
        #expect(BodyDarkening.darkened(#"<p style="color:#000">Your answer: <b>yes</b></p>"#) != nil)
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
///   inline one, then important rules', then the inline one, then the rules';
/// - what lies beneath an element is its parent's background, unless the element lays out as a
///   block, by its name or by a `display` or `float` in its style, and the parent is an inline:
///   WebKit paints an inline's background behind its own lines alone, so a block inside one sits
///   on what the nearest block sits on (final review, I1).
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
        /// What a block opening inside it sits on: its own backdrop if it lays out as a block, else
        /// its parent's, since an inline's background paints behind its own lines alone.
        let blockBackdrop: RGBA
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
    private static let paintsBgcolor: Set<String> = ["body", "table", "thead", "tbody", "tfoot", "tr", "td", "th", "col", "colgroup", "marquee"]
    /// The elements WebKit's own style sheet lays out as blocks, list items or tables.
    private static let blocks: Set<String> = [
        "html", "body", "address", "blockquote", "center", "div", "figure", "figcaption", "footer", "header", "hr", "legend", "listing",
        "main", "p", "plaintext", "pre", "search", "xmp", "article", "aside", "h1", "h2", "h3", "h4", "h5", "h6", "hgroup", "nav",
        "section", "ul", "ol", "menu", "dir", "li", "dd", "dl", "dt", "table", "caption", "thead", "tbody", "tfoot", "tr", "td", "th",
        "details", "summary", "fieldset",
    ]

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
                    let painted = [fill, colour].compactMap { $0 }.first { Self.ascii($0.value) != "currentcolor" }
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
        let root = Element(name: "html", classes: [], id: nil, colours: [PaletteColour.text.dark], backdrop: Self.page,
                           blockBackdrop: Self.page)
        var open: [Element] = [root]
        var rest = body[...]
        while !rest.isEmpty {
            guard let tag = rest.firstMatch(of: /<(\/?)([a-zA-Z][\w:-]*)((?:\s+[^\s=>]+(?:="[^"]*")?)*)\s*>/) else {
                record(rest, in: open.last!)
                break
            }
            record(rest[..<tag.range.lowerBound], in: open.last!)
            rest = rest[tag.range.upperBound...]
            let name = Self.ascii(String(tag.2))
            if !tag.1.isEmpty {
                if let index = open.lastIndex(where: { $0.name.utf8.elementsEqual(name.utf8) }), index > 0 { open.removeSubrange(index...) }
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
        let style = declarations(attributes["style"] ?? "", attribute: true)
        let classes = Set(Self.parts(Self.decoded(attributes["class"] ?? ""), at: Self.whitespace))
        let id = attributes["id"]

        let ancestors = Array(open.dropFirst())
        let picking = rules.filter { rule in rule.selectors.contains { selects($0, name: name, classes: classes, id: id, ancestors: ancestors) } }
        let styleSetsBackground = style.contains { $0.property == "background" || $0.property == "background-color" }
        let paintingRule = styleSetsBackground ? nil : picking.last(where: { $0.background != nil })
        // A block sits on what the nearest block sits on: an inline's background isn't behind it.
        let isBlock = laysOutAsBlock(name, style: style)
        let beneath = isBlock ? parent.blockBackdrop : parent.backdrop
        var backdrop = beneath
        // WebKit paints `bgcolor` on these alone (probe, round 4).
        let bgcolor = Self.paintsBgcolor.contains(name) ? attributes["bgcolor"] : nil
        if let background = background(style) ?? paintingRule?.background
            ?? bgcolor.flatMap({ RGBA(css: $0) ?? RGBA(css: "#" + $0) }) {
            backdrop = background.flattened(onto: beneath)
        } else if name == "mark" {
            backdrop = RGBA(css: "yellow")!.flattened(onto: beneath)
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
            let text = ascii(trimmed(text))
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
        return Element(name: name, classes: classes, id: id, colours: colours, fills: fills, backdrop: backdrop,
                       blockBackdrop: isBlock ? backdrop : parent.blockBackdrop)
    }

    /// Whether WebKit lays the element out as a block: by its style's `display`, if it sets one,
    /// else by its name; and whatever its display, if it floats.
    private static func laysOutAsBlock(_ name: String, style: [Declaration]) -> Bool {
        func last(_ property: String) -> String? {
            let all = style.filter { $0.property == property }
            return (all.last(where: \.important) ?? all.last).map { ascii(trimmed($0.value)) }
        }
        let display = last("display").map { !["inline", "none"].contains($0) } ?? blocks.contains(name)
        return display || last("float").map { $0 != "none" } == true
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
        let type = ascii(String(simple.prefix { $0.isLetter || $0.isNumber || $0 == "-" || $0 == "*" }))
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

    /// A style's declarations, its comments gone; "!important" may have space after the "!". A
    /// style attribute's character references are decoded first, as the browser decodes them.
    /// Read by CSS's rules: split at ";" and trimmed of CSS's whitespace alone, by code point.
    private static func declarations(_ text: String, attribute: Bool = false) -> [Declaration] {
        let text = (attribute ? decoded(text) : text.replacing("&quot;", with: "\"")).replacing(/\/\*[\s\S]*?(\*\/|$)/, with: " ")
        return parts(text, at: [";"]).compactMap { part in
            let scalars = part.unicodeScalars
            guard let colon = scalars.firstIndex(of: ":") else { return nil }
            var value = trimmed(String(scalars[scalars.index(after: colon)...]))
            let important = value.firstMatch(of: /![ \t\n\r\f]*[iI][mM][pP][oO][rR][tT][aA][nN][tT]$/)
            if let important { value = trimmed(String(value[..<important.range.lowerBound])) }
            return Declaration(property: ascii(trimmed(String(scalars[..<colon]))), value: value, important: important != nil)
        }
    }

    /// The declaration CSS applies of `property`: the last important one, else the last, of those
    /// whose value is a colour; the browser drops any other.
    private static func winning(_ property: String, in declarations: [Declaration]) -> Declaration? {
        let all = declarations.filter { $0.property == property && value($0.value) != nil }
        return all.last(where: \.important) ?? all.last
    }

    /// A colour as CSS reads it, by ASCII rules: a character outside printable ASCII, but for the
    /// whitespace between a function's arguments, makes it none. `light-dark()` draws its first
    /// colour on a page with no dark colour scheme, as a darkened page is.
    private static func value(_ text: String) -> Value? {
        let text = ascii(trimmed(text))
        guard text.unicodeScalars.allSatisfy({ (0x20...0x7E).contains($0.value) || whitespace.contains($0) }) else { return nil }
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
            case "background-color" where value(declaration.value) != nil: .some(colour(declaration.value))
            case "background" where isBackground(declaration.value): .some(tokens(declaration.value).lazy.compactMap(colour).first)
            default: nil
            }
        }
        guard let last = colours.last, let colour = last, colour.alpha > 0 else { return nil }
        return colour
    }

    /// Whether the browser keeps a `background` shorthand: each part a colour, at most one, an
    /// image, a keyword, or a length.
    private static func isBackground(_ text: String) -> Bool {
        let keywords: Set<String> = [
            "none", "repeat", "no-repeat", "repeat-x", "repeat-y", "space", "round", "scroll", "fixed", "local", "top", "bottom",
            "left", "right", "center", "auto", "cover", "contain", "border-box", "padding-box", "content-box", "text",
        ]
        let parts = tokens(ascii(text))
        let colours = parts.filter { value($0) != nil }
        return colours.count <= 1 && parts.allSatisfy { part in
            value(part) != nil || keywords.contains(part) || part.hasPrefix("url(") || part.contains("gradient(") || part.contains("image-set(")
                || part.wholeMatch(of: /-?[0-9.]+(px|em|rem|%|pt|vh|vw|ex|ch|cm|mm|in|pc)?/) != nil
        }
    }

    private static func attributes(_ text: String) -> [String: String] {
        var attributes: [String: String] = [:]
        for match in text.matches(of: /([^\s=>]+)(?:="([^"]*)")?/) where attributes[ascii(String(match.1))] == nil {
            attributes[ascii(String(match.1))] = match.2.map(String.init) ?? ""
        }
        return attributes
    }

    // Round 3: strings read as HTML and CSS read them, by code point and ASCII, not by Swift's
    // characters, case mapping or whitespace.

    /// HTML's and CSS's whitespace; CSS reads CR LF, CR and FF as LF.
    private static let whitespace: Set<Unicode.Scalar> = [" ", "\t", "\n", "\r", "\u{0C}"]

    /// ASCII letters lower-cased, and nothing else.
    private static func ascii(_ text: String) -> String {
        var result = ""
        result.unicodeScalars.append(contentsOf: text.unicodeScalars.map { ("A"..."Z").contains($0) ? Unicode.Scalar($0.value + 32)! : $0 })
        return result
    }

    /// Without CSS's whitespace at either end.
    private static func trimmed(_ text: String) -> String {
        var scalars = text.unicodeScalars[...]
        while let first = scalars.first, whitespace.contains(first) { scalars = scalars.dropFirst() }
        while let last = scalars.last, whitespace.contains(last) { scalars = scalars.dropLast() }
        return String(String.UnicodeScalarView(scalars))
    }

    /// `text` cut at each of `separators`, the empty pieces left out.
    private static func parts(_ text: String, at separators: Set<Unicode.Scalar>) -> [String] {
        var parts: [String] = []
        var current = String.UnicodeScalarView()
        for scalar in text.unicodeScalars {
            if separators.contains(scalar) {
                if !current.isEmpty { parts.append(String(current)) }
                current = String.UnicodeScalarView()
            } else {
                current.append(scalar)
            }
        }
        if !current.isEmpty { parts.append(String(current)) }
        return parts
    }

    /// A value's parts: cut at whitespace, "," and "/" outside brackets and quotes.
    private static func tokens(_ text: String) -> [String] {
        var parts: [String] = []
        var current = String.UnicodeScalarView()
        var depth = 0
        var quote: Unicode.Scalar?
        for scalar in text.unicodeScalars {
            if let open = quote {
                if scalar == open { quote = nil }
            } else if scalar == "\"" || scalar == "'" {
                quote = scalar
            } else if scalar == "(" {
                depth += 1
            } else if scalar == ")" {
                depth = max(0, depth - 1)
            } else if depth == 0, whitespace.contains(scalar) || scalar == "," || scalar == "/" {
                if !current.isEmpty { parts.append(String(current)) }
                current = String.UnicodeScalarView()
                continue
            }
            current.append(scalar)
        }
        if !current.isEmpty { parts.append(String(current)) }
        return parts
    }

    /// An attribute's value with `&quot;` and its numeric character references decoded.
    private static func decoded(_ text: String) -> String {
        text.replacing("&quot;", with: "\"").replacing(/&#([xX][0-9a-fA-F]+|[0-9]+);?/) { match in
            let digits = match.1
            let value = digits.first == "x" || digits.first == "X" ? UInt32(digits.dropFirst(), radix: 16) : UInt32(digits)
            return String(Character(value.flatMap { Unicode.Scalar($0) } ?? "\u{FFFD}"))
        }
    }
}

/// A document's tokens as a browser's tokenizer reads them (HTML, section 13.2.5), enough to
/// compare two documents. A tag name runs from the ASCII letter after "<" or "</" to whitespace,
/// "/" or ">"; an attribute value is read whole, quoted or not; comments (`<!-->` and `<!--->`
/// included, ending at `-->` or `--!>`) and bogus comments are passed over; raw-text elements hold
/// text up to their own end tag, and plaintext to the end.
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
                // `<!-->` and `<!--->` end at once; any other comment at the first `-->` or `--!>`.
                flush()
                index += 4
                if text[index...].starts(with: ">".unicodeScalars) || text[index...].starts(with: "->".unicodeScalars) {
                    index += text[index] == ">" ? 1 : 2
                    continue
                }
                while index < text.count, !text[index...].starts(with: "-->".unicodeScalars), !text[index...].starts(with: "--!>".unicodeScalars) {
                    index += 1
                }
                index = min(index + (text[index...].starts(with: "--!>".unicodeScalars) ? 4 : 3), text.count)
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
