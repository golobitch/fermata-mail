/// An account's or a calendar's colour as it shows (spec section 13, "Account and calendar
/// colours"; the owner's answer to Q3). The colour is data, stored as chosen or as the provider
/// sent it; in dark, one too dark to see on `content` is lightened in its own hue.
public nonisolated enum AccountColour {
    /// The least OKLCH lightness an account colour shows at in dark. It puts every hue at 3:1 or
    /// more on `content` (`AccountColourTests`).
    static let darkLightnessFloor = 0.67

    /// Light: the colour as stored. Dark: lightness raised to the floor (Q3), hue kept, and chroma
    /// lowered only as far as staying in sRGB needs.
    public static func shown(_ stored: RGBA, in appearance: Appearance) -> RGBA {
        let colour = ColourMath.oklab(of: stored)
        guard appearance == .dark, colour.lightness < darkLightnessFloor else { return stored }
        var raised = ColourMath.srgb(fitting: OKLab(lightness: darkLightnessFloor, chroma: colour.chroma, hue: colour.hue))
        raised.alpha = stored.alpha
        return raised
    }
}
