import Testing
@testable import FermataScreens

/// Dark mode, DM3 (spec section 13, "Account and calendar colours"; the owner's answer to Q4): an
/// event block is a tint of its calendar's colour with text of the same hue, worked out by one
/// rule in both appearances, whatever colour the calendar arrives in.
struct EventColourTests {
    /// How far, in OKLab, a sample's block or text may land from its row in the palette.
    static let tolerance = 0.03

    @Test(arguments: [Appearance.light, .dark])
    func textMeetsFourAndAHalfOnItsBlock(in appearance: Appearance) {
        for calendar in AccountColourTests.sweep {
            let block = EventColours.block(for: calendar, in: appearance)
            let ratio = ColourMath.contrast(block.text, block.background)
            #expect(ratio >= 4.5, """
                \(calendar.cssHex) in \(appearance): \(block.text.cssHex) on \(block.background.cssHex), \
                \(String(format: "%.2f", ratio)):1
                """)
        }
    }

    @Test(arguments: [Appearance.light, .dark])
    func samplesLandNearTheirRows(in appearance: Appearance) {
        let samples: [(calendar: PaletteColour, background: PaletteColour, text: PaletteColour)] = [
            (.accountBlue, .eventBlue, .eventBlueText),
            (.accountOrange, .eventOrange, .eventOrangeText),
            (.accountPurple, .eventPurple, .eventPurpleText),
        ]
        for sample in samples {
            let block = EventColours.block(for: sample.calendar.light, in: appearance)
            for (worked, row) in [(block.background, sample.background), (block.text, sample.text)] {
                let distance = oklabDistance(worked, row.value(in: appearance))
                #expect(distance <= Self.tolerance, """
                    \(row.name) in \(appearance): \(worked.cssHex), \(String(format: "%.4f", distance)) from the row's \
                    \(row.value(in: appearance).cssHex)
                    """)
            }
        }
    }

    /// A calendar in any colour gets a block of its own hue, not a grey one.
    @Test(arguments: [Appearance.light, .dark])
    func blockKeepsTheCalendarsHue(in appearance: Appearance) {
        for calendar in AccountColourTests.sweep where ColourMath.oklab(of: calendar).chroma >= 0.02 {
            let hue = ColourMath.oklab(of: calendar).hue
            let block = EventColours.block(for: calendar, in: appearance)
            for worked in [block.background, block.text] {
                let colour = ColourMath.oklab(of: worked)
                #expect(colour.chroma >= 0.02, "\(calendar.cssHex) in \(appearance): \(worked.cssHex) is grey")
                #expect(hueDifference(colour.hue, hue) < 1, "\(calendar.cssHex) in \(appearance): \(worked.cssHex) turned \(hueDifference(colour.hue, hue))°")
            }
        }
    }

    /// A grey calendar, such as the one for an unknown account, gets a grey block.
    @Test(arguments: [Appearance.light, .dark])
    func greyCalendarGetsAGreyBlock(in appearance: Appearance) {
        let block = EventColours.block(for: RGBA(css: AccountColours.unknown)!, in: appearance)
        let unknown = ColourMath.oklab(of: RGBA(css: AccountColours.unknown)!).chroma
        #expect(ColourMath.oklab(of: block.background).chroma <= unknown + 1e-4)
        #expect(ColourMath.oklab(of: block.text).chroma <= unknown + 1e-4)
    }
}
