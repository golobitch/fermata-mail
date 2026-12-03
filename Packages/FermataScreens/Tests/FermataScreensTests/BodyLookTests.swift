import FermataFixtures
import Foundation
import FermataSync
import Testing
@testable import FermataScreens

/// Dark mode, DM1 (spec section 13, "Message bodies"): which of the three ways an email shows
/// in dark, read from its sanitised HTML. Each fixture is invented mail, sanitised as the store
/// holds it.
struct BodyLookTests {
    @Test(arguments: ["gmail-reply", "apple-mail", "outlook-desktop", "outlook-web"])
    func writtenByPeopleIsDarkened(_ fixture: String) throws {
        #expect(try BodyFixtures.look(fixture) == .darkened)
    }

    /// A yellow `span` is a highlight on a run of text, not a page background.
    @Test func highlightIsDarkened() throws {
        #expect(try BodyFixtures.look("highlight") == .darkened)
    }

    @Test func colouredLinkIsDarkened() throws {
        #expect(try BodyFixtures.look("coloured-link") == .darkened)
    }

    /// `#FAFAFA` is near-white: relative luminance at least 0.9, chroma under 0.02.
    @Test func nearWhiteBodyIsDarkened() throws {
        #expect(try BodyFixtures.look("near-white-body") == .darkened)
    }

    /// The fixture set's two dark mode emails are stored as the sanitiser writes them, and sort as
    /// they are meant to: the plain email from a person is darkened, the newsletter keeps its colours.
    @Test func fixtureSetEmailsSortAsMeant() throws {
        for name in BodyFixtures.fixtureSetEmails.keys {
            let html = try BodyFixtures.stored(name)
            #expect(HTMLSanitizer.sanitize(html) == html, "\(name)")
        }
        #expect(try BodyFixtures.look("fixture-set-plain-email") == .darkened)
        #expect(try BodyFixtures.look("fixture-set-newsletter") == .ownColours(.backgroundColour))
    }

    @Test func newsletterTableBgcolorKeepsItsColours() throws {
        #expect(try BodyFixtures.look("newsletter-table-bgcolor") == .ownColours(.backgroundColour))
    }

    @Test func receiptBackgroundImageKeepsItsColours() throws {
        #expect(try BodyFixtures.look("receipt-background-image") == .ownColours(.backgroundImage))
    }

    @Test func styleBlockHeroKeepsItsColours() throws {
        #expect(try BodyFixtures.look("style-block-hero") == .ownColours(.styleRule))
    }

    /// Each of these also sets a background that is not near-white, so the dark version wins.
    @Test(arguments: ["meta-color-scheme", "supported-color-schemes", "media-prefers-dark"])
    func declaresItsOwnDarkVersion(_ fixture: String) throws {
        #expect(try BodyFixtures.look(fixture) == .ownDark)
    }

    @Test func ownDarkWinsOverOwnColours() throws {
        let newsletter = try BodyFixtures.raw("newsletter-table-bgcolor")
        let darkRule = "<style>@media (prefers-color-scheme: dark) { table { background-color: #0E1626 !important; } }</style>"
        #expect(BodyLookRule.look(ofSanitisedHTML: HTMLSanitizer.sanitize(darkRule + newsletter)) == .ownDark)
    }

    @Test func cssColorSchemeIsItsOwnDarkVersion() {
        let html = ##"<html style="color-scheme: light dark"><body bgcolor="#203040">Hello</body></html>"##
        #expect(BodyLookRule.look(ofSanitisedHTML: HTMLSanitizer.sanitize(html)) == .ownDark)
    }

    /// A rule that colours links or spans colours a run of text, as a highlight does.
    @Test func styleRuleForAnInlineElementIsAHighlight() {
        let html = "<style>a.button, span.tag { background: #0B3D2E; }</style><p>See <a class=\"button\">the plan</a>.</p>"
        #expect(BodyLookRule.look(ofSanitisedHTML: HTMLSanitizer.sanitize(html)) == .darkened)
    }

    /// No background, a transparent one, and a block's style that clears its `bgcolor` all draw nothing.
    @Test func transparentOrClearedBackgroundIsNone() {
        let html = """
            <div style="background:none">a</div><div style="background-color: transparent">b</div>\
            <td bgcolor="#1B2A4A" style="background-color:#FFFFFF">c</td><table style="background-image:none">d</table>
            """
        #expect(BodyLookRule.look(ofSanitisedHTML: HTMLSanitizer.sanitize(html)) == .darkened)
    }

    /// Old mail writes `bgcolor` without the hash, as browsers still read it.
    @Test func bgcolorWithoutAHashIsRead() {
        let html = "<table bgcolor=\"1B2A4A\"><tr><td>Hello</td></tr></table>"
        #expect(BodyLookRule.look(ofSanitisedHTML: HTMLSanitizer.sanitize(html)) == .ownColours(.backgroundColour))
    }

    @Test func nearWhiteNeedsLowChroma() {
        #expect(BodyLookRule.isNearWhite(rgba(250, 250, 250)))
        #expect(BodyLookRule.isNearWhite(rgba(244, 244, 244)), "luminance just over 0.9")
        #expect(!BodyLookRule.isNearWhite(rgba(243, 243, 243)), "luminance just under 0.9")
        #expect(!BodyLookRule.isNearWhite(rgba(255, 255, 0)), "yellow is bright, but far from white")
        #expect(BodyLookRule.isNearWhite(rgba(0, 0, 0, 0.02)), "almost clear, so the white page shows through")
    }

    /// The limits are the rule's parameters, so the body report can ask what moving one would do.
    @Test func nearWhiteLimitsCanMove() {
        #expect(!BodyLookRule.isNearWhite(rgba(240, 240, 240)), "luminance 0.87")
        #expect(BodyLookRule.isNearWhite(rgba(240, 240, 240), limits: NearWhiteLimits(luminance: 0.85)))
        #expect(!BodyLookRule.isNearWhite(rgba(244, 244, 244), limits: NearWhiteLimits(luminance: 0.95)), "luminance 0.905")
        #expect(!BodyLookRule.isNearWhite(rgba(255, 250, 240), limits: NearWhiteLimits(chroma: 0.01)), "chroma 0.014")
        #expect(BodyLookRule.isNearWhite(rgba(255, 244, 224), limits: NearWhiteLimits(chroma: 0.04)), "chroma 0.029")
        #expect(NearWhiteLimits.standard == NearWhiteLimits(luminance: 0.9, chroma: 0.02))
        #expect(NearWhiteLimits() == .standard)
    }

    /// `#F0F0F0` sits between the luminance limits 0.85 and 0.9: its colours are kept now, and
    /// it would be darkened only if the luminance limit came down to 0.85.
    @Test func greyBetweenTheLuminanceLimitsMovesOnlyWhenTheLimitComesDown() throws {
        let html = try BodyFixtures.stored("near-line-grey")
        #expect(BodyLookRule.look(ofSanitisedHTML: html) == .ownColours(.backgroundColour))
        #expect(BodyLookRule.look(ofSanitisedHTML: html, nearWhite: NearWhiteLimits(luminance: 0.85)) == .darkened)
        for limits in [NearWhiteLimits(luminance: 0.95), NearWhiteLimits(chroma: 0.01), NearWhiteLimits(chroma: 0.04)] {
            #expect(BodyLookRule.look(ofSanitisedHTML: html, nearWhite: limits) == .ownColours(.backgroundColour))
        }
    }
}

extension BodyLookTests {
    /// DM5 fix round 2: the rule sorts every fixture, the four bodies the re-review found, and
    /// `image-set()` in its forms as DM1's rule did, probed at 4554fba. A background holding a
    /// `url()` or a gradient anywhere, in an `image-set()` too, is an image.
    @Test func looksAreDM1s() throws {
        let fixtures: [String: BodyLook] = [
            "apple-mail": .darkened, "coloured-link": .darkened, "gmail-reply": .darkened, "highlight": .darkened,
            "hostile-dark-box": .darkened, "hostile-near-white": .darkened, "media-prefers-dark": .ownDark,
            "meta-color-scheme": .ownDark, "near-line-grey": .ownColours(.backgroundColour), "near-white-body": .darkened,
            "newsletter-table-bgcolor": .ownColours(.backgroundColour), "outlook-desktop": .darkened, "outlook-web": .darkened,
            "outlook-web-new": .darkened, "receipt-background-image": .ownColours(.backgroundImage),
            "style-block-hero": .ownColours(.styleRule), "supported-color-schemes": .ownDark,
            "fixture-set-newsletter": .ownColours(.backgroundColour), "fixture-set-plain-email": .darkened,
        ]
        #expect(Set(try BodyFixtures.allNames()) == Set(fixtures.keys))
        for (name, look) in fixtures {
            #expect(try BodyFixtures.look(name) == look, "\(name)")
        }
        let image = "url(data:image/png;base64,AAAA)"
        let bodies: [(String, BodyLook)] = [
            (#"<div style="background:#fff &#00000059;background-image:\#(image)">t</div>"#, .ownColours(.backgroundImage)),
            (#"<div style="background:#fff &foo;background-image:\#(image)">t</div>"#, .ownColours(.backgroundImage)),
            (#"<td style="background:#ffffff -webkit-image-set(\#(image) 1x)">t</td>"#, .ownColours(.backgroundImage)),
            (#"<div style="background-color:#fff;background-image:image-set(\#(image) 1x)">t</div>"#, .ownColours(.backgroundImage)),
            (#"<div style="background-image:image-set(\#(image) 1x)">t</div>"#, .ownColours(.backgroundImage)),
            (#"<div style="background-image:-webkit-image-set(\#(image) 1x, url(data:image/png;base64,BBBB) 2x)">t</div>"#,
             .ownColours(.backgroundImage)),
            (#"<table style="background:-webkit-image-set(\#(image) 1x) #fff"><tr><td>t</td></tr></table>"#, .ownColours(.backgroundImage)),
            (#"<div style="background:#fff image-set(\#(image) 1x, url(data:image/png;base64,BBBB) 2x) no-repeat">t</div>"#,
             .ownColours(.backgroundImage)),
            (#"<style>.hero{background-image:image-set(\#(image) 1x)}</style><div class="hero">t</div>"#, .ownColours(.styleRule)),
            (#"<style>td{background:-webkit-image-set(\#(image) 1x)}</style><table><tr><td>t</td></tr></table>"#, .ownColours(.styleRule)),
            (#"<div style="background-image:image-set('data:image/png;base64,AAAA' 1x)">t</div>"#, .darkened),
            (#"<div style="background:#fff &ampx;background-image:\#(image)">t</div>"#, .ownColours(.backgroundImage)),
            (#"<div style="background:#fff &#0000000059;background-image:\#(image)">t</div>"#, .ownColours(.backgroundImage)),
            (#"<div style="background:#fff &#x000003B;background-image:\#(image)">t</div>"#, .ownColours(.backgroundImage)),
        ]
        for (raw, look) in bodies {
            #expect(BodyLookRule.look(ofSanitisedHTML: HTMLSanitizer.sanitize(raw)) == look, "\(raw)")
        }
    }
}

/// The invented message bodies in Fixtures/Bodies, and the two the fixture set holds for dark mode.
nonisolated enum BodyFixtures {
    /// The fixture set's plain email from a person and its newsletter (mail.json), by name.
    static let fixtureSetEmails = [
        "fixture-set-plain-email": UUID(uuidString: "00000004-0000-0000-0000-000000000011")!,
        "fixture-set-newsletter": UUID(uuidString: "00000004-0000-0000-0000-000000000012")!,
    ]

    /// Every body there is a fixture for: each file in Fixtures/Bodies, then the fixture set's two.
    static func allNames() throws -> [String] {
        let urls = try #require(Bundle.module.urls(forResourcesWithExtension: "html", subdirectory: "Fixtures/Bodies"))
        return urls.map { $0.deletingPathExtension().lastPathComponent }.sorted() + fixtureSetEmails.keys.sorted()
    }

    static func raw(_ name: String) throws -> String {
        let url = try #require(Bundle.module.url(forResource: name, withExtension: "html", subdirectory: "Fixtures/Bodies"))
        return try String(contentsOf: url, encoding: .utf8)
    }

    /// As the store holds it: sanitised when it was downloaded. The fixture set holds its two so.
    static func stored(_ name: String) throws -> String {
        if let messageID = fixtureSetEmails[name] {
            let body = try #require(try FixtureSet.load().bodies.first { $0.messageID == messageID })
            return try #require(body.sanitizedHTML)
        }
        return HTMLSanitizer.sanitize(try raw(name))
    }

    /// The document `BodyPolicy` showed the body in before dark mode, as its bytes: written to
    /// Fixtures/LightDocuments, and to its Allowed folder for remote content allowed, by the code
    /// as it was then (DM5, ruling 2; fix round 1).
    static func lightDocument(_ name: String, remote: RemoteContent = .blocked) throws -> [UInt8] {
        let folder = switch remote {
        case .blocked: "Fixtures/LightDocuments"
        case .allowed: "Fixtures/LightDocuments/Allowed"
        }
        let url = try #require(Bundle.module.url(forResource: name, withExtension: "html", subdirectory: folder))
        return Array(try Data(contentsOf: url))
    }

    static func look(_ name: String) throws -> BodyLook {
        BodyLookRule.look(ofSanitisedHTML: try stored(name))
    }
}
