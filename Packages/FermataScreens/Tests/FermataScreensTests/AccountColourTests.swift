import Testing
@testable import FermataScreens

/// Dark mode, DM3 (spec section 13, "Account and calendar colours"; the owner's answer to Q3): an
/// account's or a calendar's colour shows as stored in light, and in dark no darker than an OKLCH
/// lightness of 0.67, in its own hue.
struct AccountColourTests {
    /// How far, in OKLab, a sample may land from its row in the palette.
    static let tolerance = 0.04

    /// A colour is stored as "#RRGGBB" (DM4, ruling 6: read here, not in the app).
    @Test func storedColourIsRead() {
        #expect(AccountColours.stored("#3B6FE0") == RGBA(red: 0x3B / 255, green: 0x6F / 255, blue: 0xE0 / 255))
    }

    @Test func shortStoredColourIsRead() {
        #expect(AccountColours.stored("#F90") == RGBA(red: 1, green: 0x99 / 255, blue: 0))
    }

    /// One that doesn't read shows as the unknown account's grey.
    @Test func unreadableStoredColourIsTheUnknownGrey() {
        #expect(AccountColours.stored("not a colour") == RGBA(css: AccountColours.unknown))
        #expect(AccountColours.stored("") == RGBA(css: AccountColours.unknown))
    }

    @Test func lightIsUnchanged() {
        for colour in Self.sweep {
            #expect(AccountColour.shown(colour, in: .light) == colour, "\(colour.cssHex)")
        }
    }

    @Test func darkReachesThreeToOne() {
        let content = PaletteColour.content.dark
        for colour in Self.sweep {
            let shown = AccountColour.shown(colour, in: .dark)
            let ratio = ColourMath.contrast(shown, content)
            #expect(ratio >= 3, "\(colour.cssHex) shows as \(shown.cssHex) in dark: \(String(format: "%.2f", ratio)):1 on content")
        }
    }

    /// Only a colour under the floor is raised, and only to the floor.
    @Test func lightnessRisesToTheFloor() {
        for colour in Self.sweep {
            let stored = ColourMath.oklab(of: colour).lightness
            let shown = ColourMath.oklab(of: AccountColour.shown(colour, in: .dark)).lightness
            #expect(abs(shown - max(stored, 0.67)) < 1e-4, "\(colour.cssHex): lightness \(stored) shows as \(shown)")
        }
        #expect(AccountColour.shown(PaletteColour.accountOrange.light, in: .dark) == PaletteColour.accountOrange.light)
    }

    @Test func hueIsKept() {
        for colour in Self.sweep where ColourMath.oklab(of: colour).chroma >= 0.02 {
            let shown = AccountColour.shown(colour, in: .dark)
            let turn = hueDifference(ColourMath.oklab(of: colour).hue, ColourMath.oklab(of: shown).hue)
            #expect(turn < 0.5, "\(colour.cssHex) shows as \(shown.cssHex), its hue moved \(turn)°")
        }
    }

    /// Final review, L83: chroma is lowered only as far as staying in sRGB needs. A colour raised
    /// to the floor keeps its chroma where that fits in sRGB; where it doesn't, it sits on sRGB's
    /// edge, so a little more chroma would leave it.
    @Test func chromaIsLoweredOnlyAsFarAsSRGBNeeds() {
        let floor = AccountColour.darkLightnessFloor
        var (kept, fitted) = (0, 0)
        for colour in Self.sweep {
            let stored = ColourMath.oklab(of: colour)
            guard stored.lightness < floor else { continue }
            let shown = ColourMath.oklab(of: AccountColour.shown(colour, in: .dark))
            if ColourMath.srgb(of: OKLab(lightness: floor, chroma: stored.chroma, hue: stored.hue)) != nil {
                kept += 1
                #expect(abs(shown.chroma - stored.chroma) < 1e-3, "\(colour.cssHex): chroma \(stored.chroma) shows as \(shown.chroma)")
            } else {
                fitted += 1
                #expect(shown.chroma < stored.chroma, "\(colour.cssHex)")
                let more = OKLab(lightness: floor, chroma: shown.chroma + 0.002, hue: stored.hue)
                #expect(ColourMath.srgb(of: more) == nil, "\(colour.cssHex): chroma \(shown.chroma) is short of sRGB's edge")
            }
        }
        #expect(kept > 0 && fitted > 0, "kept \(kept), fitted \(fitted)")
    }

    @Test func samplesLandNearTheirRows() {
        for sample in [PaletteColour.accountBlue, .accountOrange, .accountPurple] {
            let shown = AccountColour.shown(sample.light, in: .dark)
            let distance = oklabDistance(shown, sample.dark)
            #expect(distance <= Self.tolerance, """
                \(sample.name): \(sample.light.cssHex) shows as \(shown.cssHex) in dark, \
                \(String(format: "%.4f", distance)) from the row's \(sample.dark.cssHex)
                """)
        }
    }

    /// The colours tried: the six new accounts are given, the grey for an unknown one, black and
    /// white, and 36 hues at three lightnesses, fully saturated, as calendars can arrive in any colour.
    static let sweep: [RGBA] = {
        let data = AccountColours.forNewAccounts + [AccountColours.unknown, "#000000", "#FFFFFF"]
        let hues = stride(from: 0, to: 360, by: 10).flatMap { hue in
            [25, 50, 75].map { lightness in "hsl(\(hue), 100%, \(lightness)%)" }
        }
        return (data + hues).map { RGBA(css: $0)! }
    }()
}

/// The distance between two colours in OKLab: lightness, and the two axes of chroma and hue.
nonisolated func oklabDistance(_ one: RGBA, _ other: RGBA) -> Double {
    let (a, b) = (ColourMath.oklab(of: one), ColourMath.oklab(of: other))
    let differences = [a.lightness - b.lightness, a.a - b.a, a.b - b.b]
    return differences.map { $0 * $0 }.reduce(0, +).squareRoot()
}

/// How far apart two hues are, in degrees, the short way round.
nonisolated func hueDifference(_ one: Double, _ other: Double) -> Double {
    let turn = abs(one - other).truncatingRemainder(dividingBy: 360)
    return min(turn, 360 - turn)
}
