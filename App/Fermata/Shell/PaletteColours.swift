import AppKit
import FermataScreens
import SwiftUI

extension NSColor {
    /// A palette colour (spec section 13) that resolves to its light or dark value by the
    /// appearance it is drawn in. A `cgColor` taken from it is fixed at the appearance current then.
    static func palette(_ colour: PaletteColour) -> NSColor {
        NSColor(name: colour.name) { appearance in
            NSColor(rgba: colour.value(in: appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? .dark : .light))
        }
    }

    /// A colour from FermataScreens, such as one a rule worked out for an appearance. It stays as
    /// it is, whatever the appearance it is drawn in.
    convenience init(rgba colour: RGBA) {
        self.init(srgbRed: colour.red, green: colour.green, blue: colour.blue, alpha: colour.alpha)
    }
}

extension Color {
    /// A palette colour, resolved by the appearance of the view that draws it.
    init(palette colour: PaletteColour) {
        self.init(nsColor: .palette(colour))
    }

    /// A colour from FermataScreens, such as one a rule worked out for an appearance. It stays as
    /// it is, whatever the appearance it is drawn in.
    init(rgba colour: RGBA) {
        self.init(.sRGB, red: colour.red, green: colour.green, blue: colour.blue, opacity: colour.alpha)
    }
}
