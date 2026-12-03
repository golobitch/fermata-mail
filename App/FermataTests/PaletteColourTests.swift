import AppKit
import FermataScreens
import SwiftUI
import Testing
@testable import Fermata

/// Dark mode, DM2: palette names become `Color` and `NSColor`, resolved by the appearance they
/// are drawn in.
@MainActor
struct PaletteColourTests {
    @Test func colourResolvesTheLightValue() throws {
        var light = EnvironmentValues()
        light.colorScheme = .light
        for colour in Palette.all {
            let appKit = try Self.resolve(NSColor.palette(colour), in: .aqua)
            Self.expectEqual(appKit, colour.light, colour.name)
            let swiftUI = Color(palette: colour).resolve(in: light)
            Self.expectEqual(RGBA(red: Double(swiftUI.red), green: Double(swiftUI.green), blue: Double(swiftUI.blue),
                                  alpha: Double(swiftUI.opacity)), colour.light, colour.name)
        }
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

    /// Within half a step of eight bits per channel.
    static func expectEqual(_ actual: RGBA, _ expected: RGBA, _ name: String, sourceLocation: SourceLocation = #_sourceLocation) {
        let channels = [(actual.red, expected.red), (actual.green, expected.green), (actual.blue, expected.blue),
                        (actual.alpha, expected.alpha)]
        #expect(channels.allSatisfy { abs($0 - $1) < 0.5 / 255 }, "\(name): \(actual), not \(expected)",
                sourceLocation: sourceLocation)
    }
}
