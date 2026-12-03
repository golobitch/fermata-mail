import AppKit
import FermataScreens
import SwiftUI

/// Colours, sizes and type from design/mock/README.md and the mock's markup. Every colour is a
/// palette colour (spec section 13), resolved by the appearance it is drawn in.
enum Theme {
    // Colours: surfaces
    static let content = Color(palette: .content)
    static let sidebar = Color(palette: .sidebar)
    static let sidebarBorder = Color(palette: .sidebarBorder)
    static let rail = Color(palette: .rail)
    static let panel = Color(palette: .panel)
    static let elevated = Color(palette: .elevated)
    static let field = Color(palette: .field)
    static let hairline = Color(palette: .hairline)
    static let hourLine = Color(palette: .hourLine)
    static let weekend = Color(palette: .weekend)
    static let control = Color(palette: .control)
    static let dashed = Color(palette: .dashed)
    static let ring = Color(palette: .ring)
    static let selectedRow = Color(palette: .selectedRow)
    static let avatar = Color(palette: .avatar)
    static let pressed = Color(palette: .pressed)
    static let segmentTrack = Color(palette: .segmentTrack)
    static let segmentPill = Color(palette: .segmentPill)
    static let segmentShadow = Color(palette: .segmentShadow)
    // Colours: text, icons and the accent
    static let text = Color(palette: .text)
    static let secondary = Color(palette: .secondary)
    static let toolbarIcon = Color(palette: .toolbarIcon)
    /// A fill: primary buttons, the selected message, today. `onAccent` goes on it.
    static let accent = Color(palette: .accent)
    /// The accent as text, an icon, an outline or a mark.
    static let accentText = Color(palette: .accentText)
    static let accentTint = Color(palette: .accentTint)
    static let chipOnSelection = Color(palette: .chipOnSelection)
    static let onAccent = Color(palette: .onAccent)
    // Colours: notices
    static let warningBackground = Color(palette: .warningBackground)
    static let warningText = Color(palette: .warningText)
    static let goodBackground = Color(palette: .goodBackground)
    static let goodText = Color(palette: .goodText)
    static let badBackground = Color(palette: .badBackground)
    static let badText = Color(palette: .badText)
    static let errorText = Color(palette: .errorText)
    static let allowedText = Color(palette: .allowedText)
    static let nowLine = Color(palette: .nowLine)
    // Colours: the small windows drawn on the Appearance cards
    static let sketchMid = Color(palette: .sketchMid)
    static let sketchFaint = Color(palette: .sketchFaint)
    static let sketchSoft = Color(palette: .sketchSoft)

    /// An event block's background and text, worked out from its calendar's colour by one rule in
    /// both appearances (spec section 13, `EventColours`). Views ask for `.light` until the app
    /// follows the theme (DM4).
    static func eventTint(_ calendarHex: String, in appearance: Appearance) -> (background: Color, text: Color) {
        let block = EventColours.block(for: storedColour(calendarHex), in: appearance)
        return (Color(rgba: block.background), Color(rgba: block.text))
    }

    /// A colour that is data, stored as "#RRGGBB" (spec section 13). One that doesn't read shows
    /// as the unknown account's grey.
    static func storedColour(_ hex: String) -> RGBA {
        RGBA(css: hex) ?? RGBA(css: AccountColours.unknown)!
    }

    // Sizes
    static let sidebarWidth: CGFloat = 220
    static let settingsSidebarWidth: CGFloat = 200
    static let headerHeight: CGFloat = 52
    static let sidebarRowHeight: CGFloat = 28
    static let accountRowHeight: CGFloat = 40
    static let railWidth: CGFloat = 256

    // Type
    static let body = Font.system(size: 13)
    static let label = Font.system(size: 11)
    static let labelBold = Font.system(size: 11, weight: .semibold)
    static let paneTitle = Font.system(size: 15, weight: .bold)
    static let messageTitle = Font.system(size: 22, weight: .bold)
    static let settingsTitle = Font.system(size: 20, weight: .bold)

    /// The height of `count` lines of the system font at `size`, as AppKit sets them. A field
    /// that keeps room for several lines takes this height rather than
    /// `lineLimit(_:reservesSpace:)`, which now and then reserved a point more a line, so the
    /// field's height changed from one launch to the next (DM2 review, `calendar-week`).
    static func lines(_ count: Int, ofSize size: CGFloat) -> CGFloat {
        CGFloat(count) * NSLayoutManager().defaultLineHeight(for: .systemFont(ofSize: size))
    }
}

extension Color {
    /// An account's or a calendar's colour, stored as "#RRGGBB", as it shows in `appearance`: as
    /// stored in light, raised in dark (spec section 13, `AccountColour`). Views ask for `.light`
    /// until the app follows the theme (DM4).
    init(account hex: String, in appearance: Appearance) {
        self.init(rgba: AccountColour.shown(Theme.storedColour(hex), in: appearance))
    }
}

extension NSColor {
    /// An account's or a calendar's colour as it shows in `appearance`, for AppKit.
    convenience init(account hex: String, in appearance: Appearance) {
        self.init(rgba: AccountColour.shown(Theme.storedColour(hex), in: appearance))
    }
}
