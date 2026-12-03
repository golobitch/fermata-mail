import AppKit
import FermataScreens
import SwiftUI
import Testing
@testable import Fermata

/// Dark mode, DM2 and DM3: palette names become `Color` and `NSColor`, resolved by the appearance
/// they are drawn in, and the colours FermataScreens' rules work out become fixed ones.
@MainActor
struct PaletteColourTests {
    @Test func colourResolvesTheLightValue() throws {
        var light = EnvironmentValues()
        light.colorScheme = .light
        for colour in Palette.all {
            let appKit = try Self.resolve(NSColor.palette(colour), in: .aqua)
            Self.expectEqual(appKit, colour.light, colour.name)
            Self.expectEqual(Self.rgba(Color(palette: colour).resolve(in: light)), colour.light, colour.name)
        }
    }

    /// Account colours and event blocks are data, worked out by FermataScreens' rules for the
    /// appearance a view asks for (DM3; DM4 passes the window's), whatever it is drawn in.
    @Test func accountAndEventColoursComeFromTheRules() throws {
        let environment = EnvironmentValues()
        let stored = PaletteColour.accountPurple.light
        for appearance in [Appearance.light, .dark] {
            let shown = AccountColour.shown(stored, in: appearance)
            Self.expectEqual(try Self.resolve(NSColor(account: stored.cssHex, in: appearance), in: .aqua), shown, "account, AppKit")
            Self.expectEqual(Self.rgba(Color(account: stored.cssHex, in: appearance).resolve(in: environment)), shown, "account")
            let block = EventColours.block(for: stored, in: appearance)
            let tint = Theme.eventTint(stored.cssHex, in: appearance)
            Self.expectEqual(Self.rgba(tint.background.resolve(in: environment)), block.background, "event block")
            Self.expectEqual(Self.rgba(tint.text.resolve(in: environment)), block.text, "event text")
        }
        #expect(Theme.storedColour("not a colour") == RGBA(css: AccountColours.unknown))
    }

    /// The asset catalog's accent tints the controls AppKit and SwiftUI draw themselves, so it
    /// stays the palette's `accent` in both appearances. The colour check leaves it alone.
    @Test func accentAssetMatchesPalette() throws {
        let asset = try #require(NSColor(named: "AccentColor"))
        Self.expectEqual(try Self.resolve(asset, in: .aqua), PaletteColour.accent.light, "light")
        Self.expectEqual(try Self.resolve(asset, in: .darkAqua), PaletteColour.accent.dark, "dark")
    }

    static func resolve(_ colour: NSColor, in name: NSAppearance.Name) throws -> RGBA {
        let appearance = try #require(NSAppearance(named: name))
        var resolved: NSColor?
        appearance.performAsCurrentDrawingAppearance { resolved = colour.usingColorSpace(.sRGB) }
        let srgb = try #require(resolved)
        return RGBA(red: srgb.redComponent, green: srgb.greenComponent, blue: srgb.blueComponent, alpha: srgb.alphaComponent)
    }

    static func rgba(_ resolved: Color.Resolved) -> RGBA {
        RGBA(red: Double(resolved.red), green: Double(resolved.green), blue: Double(resolved.blue), alpha: Double(resolved.opacity))
    }

    /// Within half a step of eight bits per channel.
    static func expectEqual(_ actual: RGBA, _ expected: RGBA, _ name: String, sourceLocation: SourceLocation = #_sourceLocation) {
        let channels = [(actual.red, expected.red), (actual.green, expected.green), (actual.blue, expected.blue),
                        (actual.alpha, expected.alpha)]
        #expect(channels.allSatisfy { abs($0 - $1) < 0.5 / 255 }, "\(name): \(actual), not \(expected)",
                sourceLocation: sourceLocation)
    }
}
