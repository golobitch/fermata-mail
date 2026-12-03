import Testing
@testable import FermataScreens

/// Dark mode, DM1 and DM3: reading the colours mail writes, the measures the body rule needs
/// (relative luminance, OKLab chroma), contrast, and the way back from OKLCH to sRGB.
struct ColourMathTests {
    @Test(arguments: [
        ("#FFF", rgba(255, 255, 255)),
        ("#fafafa", rgba(250, 250, 250)),
        ("#1B2A4A", rgba(27, 42, 74)),
        ("#0008", rgba(0, 0, 0, 136.0 / 255)),
        ("#FFFF0080", rgba(255, 255, 0, 128.0 / 255)),
        ("  #1b2a4a !important ", rgba(27, 42, 74)),
    ])
    func readsHex(_ text: String, _ expected: RGBA) throws {
        try Self.expectClose(RGBA(css: text), expected)
    }

    @Test(arguments: [
        ("rgb(255, 255, 0)", rgba(255, 255, 0)),
        ("RGB(255,255,255)", rgba(255, 255, 255)),
        ("rgba(0, 0, 0, 0.5)", rgba(0, 0, 0, 0.5)),
        ("rgb(255 128 0 / 25%)", rgba(255, 128, 0, 0.25)),
        ("rgb(100%, 50%, 0%)", rgba(255, 127.5, 0)),
        ("hsl(0, 100%, 50%)", rgba(255, 0, 0)),
        ("hsla(120deg 100% 25% / 0.5)", rgba(0, 127.5, 0, 0.5)),
        ("hsl(0.5turn, 100%, 50%)", rgba(0, 255, 255)),
    ])
    func readsFunctions(_ text: String, _ expected: RGBA) throws {
        try Self.expectClose(RGBA(css: text), expected)
    }

    @Test(arguments: [
        ("white", rgba(255, 255, 255)),
        ("Yellow", rgba(255, 255, 0)),
        ("whitesmoke", rgba(245, 245, 245)),
        ("rebeccapurple", rgba(102, 51, 153)),
        ("windowtext", rgba(0, 0, 0)),
        ("transparent", rgba(0, 0, 0, 0)),
    ])
    func readsNames(_ text: String, _ expected: RGBA) throws {
        try Self.expectClose(RGBA(css: text), expected)
    }

    @Test(arguments: ["", "none", "inherit", "currentColor", "#12", "#GGGGGG", "url(x.png)", "var(--brand)", "rgb(1, 2)", "notacolour"])
    func refusesWhatIsNotAColour(_ text: String) {
        #expect(RGBA(css: text) == nil)
    }

    @Test func relativeLuminance() {
        #expect(abs(ColourMath.relativeLuminance(of: rgba(255, 255, 255)) - 1) < 1e-9)
        #expect(abs(ColourMath.relativeLuminance(of: rgba(0, 0, 0))) < 1e-9)
        #expect(abs(ColourMath.relativeLuminance(of: rgba(128, 128, 128)) - 0.2159) < 1e-3)
        #expect(abs(ColourMath.relativeLuminance(of: rgba(255, 255, 0)) - 0.9278) < 1e-3)
        #expect(abs(ColourMath.relativeLuminance(of: rgba(250, 250, 250)) - 0.9560) < 1e-3)
    }

    /// Reference values from Björn Ottosson's OKLab.
    @Test func oklab() {
        let white = ColourMath.oklab(of: rgba(255, 255, 255))
        #expect(abs(white.lightness - 1) < 1e-3)
        #expect(white.chroma < 1e-3)
        #expect(ColourMath.oklab(of: rgba(128, 128, 128)).chroma < 1e-3, "a grey has no chroma")
        let red = ColourMath.oklab(of: rgba(255, 0, 0))
        #expect(abs(red.lightness - 0.6280) < 1e-3)
        #expect(abs(red.chroma - 0.2577) < 1e-3)
        let blue = ColourMath.oklab(of: rgba(0, 0, 255))
        #expect(abs(blue.lightness - 0.4520) < 1e-3)
        #expect(abs(blue.chroma - 0.3132) < 1e-3)
    }

    /// OKLCH values from CSS Color 4's examples.
    @Test(arguments: [
        (rgba(255, 0, 0), 0.62796, 0.25768, 29.234),
        (rgba(0, 0, 255), 0.45201, 0.31321, 264.052),
        (rgba(0, 128, 0), 0.51975, 0.17686, 142.495),
    ])
    func oklch(_ colour: RGBA, _ lightness: Double, _ chroma: Double, _ hue: Double) {
        let lab = ColourMath.oklab(of: colour)
        #expect(abs(lab.lightness - lightness) < 1e-4)
        #expect(abs(lab.chroma - chroma) < 1e-4)
        #expect(abs(lab.hue - hue) < 0.01)
    }

    /// sRGB to OKLab and back gives the colour it started from, by way of OKLCH too.
    @Test(arguments: [rgba(255, 255, 255), rgba(0, 0, 0), rgba(28, 28, 30), rgba(59, 111, 224), rgba(240, 154, 26),
                      rgba(91, 42, 134), rgba(10, 124, 134), rgba(255, 0, 0), rgba(0, 255, 255)])
    func roundTrips(_ colour: RGBA) throws {
        let lab = ColourMath.oklab(of: colour)
        try Self.expectClose(ColourMath.srgb(fitting: lab), colour, within: 1e-5)
        try Self.expectClose(ColourMath.srgb(fitting: OKLab(lightness: lab.lightness, chroma: lab.chroma, hue: lab.hue)), colour,
                             within: 1e-5)
    }

    /// A colour outside sRGB keeps its lightness and hue, and loses only as much chroma as it must.
    @Test func fittingLowersChromaOnlyAsFarAsItMust() {
        for hue in stride(from: 0.0, to: 360, by: 10) {
            let wanted = OKLab(lightness: 0.67, chroma: 0.4, hue: hue)
            #expect(ColourMath.srgb(of: wanted) == nil, "hue \(hue): chroma 0.4 lies outside sRGB")
            let fitted = ColourMath.oklab(of: ColourMath.srgb(fitting: wanted))
            #expect(abs(fitted.lightness - 0.67) < 1e-4, "hue \(hue): lightness \(fitted.lightness)")
            #expect(hueDifference(fitted.hue, hue) < 0.1, "hue \(hue): turned to \(fitted.hue)")
            let more = OKLab(lightness: 0.67, chroma: fitted.chroma + 0.001, hue: hue)
            #expect(ColourMath.srgb(of: more) == nil, "hue \(hue): chroma \(fitted.chroma) could have been higher")
        }
    }

    /// WCAG 2's contrast ratio, the same whichever colour comes first.
    @Test func contrast() {
        #expect(abs(ColourMath.contrast(rgba(0, 0, 0), rgba(255, 255, 255)) - 21) < 1e-9)
        #expect(abs(ColourMath.contrast(rgba(255, 255, 255), rgba(0, 0, 0)) - 21) < 1e-9)
        #expect(abs(ColourMath.contrast(rgba(10, 124, 134), rgba(10, 124, 134)) - 1) < 1e-9)
        #expect(abs(ColourMath.contrast(rgba(118, 118, 118), rgba(255, 255, 255)) - 4.54) < 0.01)
        #expect(abs(ColourMath.contrast(rgba(255, 255, 255), rgba(28, 28, 30)) - 17.01) < 0.01)
    }

    @Test func flattensAlphaOntoWhatIsBelow() throws {
        let white = rgba(255, 255, 255)
        try Self.expectClose(rgba(0, 0, 0, 0.5).flattened(onto: white), rgba(127.5, 127.5, 127.5))
        try Self.expectClose(rgba(0, 0, 0, 0).flattened(onto: white), white)
        try Self.expectClose(rgba(27, 42, 74).flattened(onto: white), rgba(27, 42, 74))
    }

    static func expectClose(_ actual: RGBA?, _ expected: RGBA, within tolerance: Double = 1e-6,
                            sourceLocation: SourceLocation = #_sourceLocation) throws {
        let actual = try #require(actual, sourceLocation: sourceLocation)
        let components = [(actual.red, expected.red), (actual.green, expected.green), (actual.blue, expected.blue),
                          (actual.alpha, expected.alpha)]
        #expect(components.allSatisfy { abs($0 - $1) < tolerance }, "\(actual) is not \(expected)", sourceLocation: sourceLocation)
    }
}

/// A colour from 0–255 components, as mail writes them.
nonisolated func rgba(_ red: Double, _ green: Double, _ blue: Double, _ alpha: Double = 1) -> RGBA {
    RGBA(red: red / 255, green: green / 255, blue: blue / 255, alpha: alpha)
}
