import Testing
@testable import FermataScreens

/// Dark mode, DM3 (spec section 13, "The palette"): every colour the app draws on another meets
/// its target in both appearances, 4.5:1 for text and 3:1 for a mark.
struct ContrastTests {
    @Test(arguments: [Appearance.light, .dark])
    func everyPairMeetsItsTarget(in appearance: Appearance) {
        for pair in Palette.pairs {
            let ratio = Self.ratio(of: pair, in: appearance)
            let target = pair.drawn == .text ? 4.5 : 3
            #expect(ratio >= target, """
                \(pair.foreground.name) on \(pair.background.name) as \(pair.drawn) in \(appearance): \
                \(String(format: "%.2f", ratio)):1, under \(target)
                """)
        }
    }

    /// What the eye sees: a background with an alpha lies over `content`, and a foreground with
    /// an alpha over that background, both in the same appearance (`Palette.pairs`).
    static func ratio(of pair: PalettePair, in appearance: Appearance) -> Double {
        let content = PaletteColour.content.value(in: appearance)
        let background = pair.background.value(in: appearance).flattened(onto: content)
        let foreground = pair.foreground.value(in: appearance).flattened(onto: background)
        return ColourMath.contrast(foreground, background)
    }
}
