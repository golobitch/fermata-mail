import AppKit
import FermataScreens
import SwiftUI

extension NSColor {
    /// A palette colour (spec section 13) that resolves to its light or dark value by the
    /// appearance it is drawn in. A `cgColor` taken from it is fixed at the appearance current then.
    static func palette(_ colour: PaletteColour) -> NSColor {
        NSColor(name: colour.name) { appearance in
            let value = appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? colour.dark : colour.light
            return NSColor(srgbRed: value.red, green: value.green, blue: value.blue, alpha: value.alpha)
        }
    }
}

extension Color {
    /// A palette colour, resolved by the appearance of the view that draws it.
    init(palette colour: PaletteColour) {
        self.init(nsColor: .palette(colour))
    }
}
