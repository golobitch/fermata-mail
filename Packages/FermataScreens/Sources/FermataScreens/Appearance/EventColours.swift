/// An event block's colours, worked out from its calendar's colour by one rule in both appearances
/// (spec section 13, "Account and calendar colours"; the owner's answer to Q4): a light tint with
/// dark text in light, a dark tint with light text in dark, all in the calendar's hue. Calendars
/// arrive in any colour, so nothing is looked up. The palette's `eventBlue`, `eventOrange` and
/// `eventPurple` rows, and their text, are what the rule gives the three sample colours, near
/// enough (`EventColourTests`).
public nonisolated enum EventColours {
    public static func block(for calendar: RGBA, in appearance: Appearance) -> (background: RGBA, text: RGBA) {
        let colour = ColourMath.oklab(of: calendar)
        let tones = appearance == .light ? light : dark
        return (tones.background.colour(for: colour), tones.text.colour(for: colour))
    }

    /// One part of a block: an OKLCH lightness, and the most chroma it takes. The chroma is never
    /// more than the calendar's own, so a grey calendar gives a grey block, and it is lowered
    /// further where staying in sRGB needs. The hue is the calendar's.
    struct Tone {
        let lightness: Double
        let chroma: Double

        func colour(for calendar: OKLab) -> RGBA {
            ColourMath.srgb(fitting: OKLab(lightness: lightness, chroma: min(chroma, calendar.chroma), hue: calendar.hue))
        }
    }

    static let light = (background: Tone(lightness: 0.93, chroma: 0.045), text: Tone(lightness: 0.36, chroma: 0.12))
    static let dark = (background: Tone(lightness: 0.31, chroma: 0.055), text: Tone(lightness: 0.86, chroma: 0.10))
}
