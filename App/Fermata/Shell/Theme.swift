import AppKit
import SwiftUI

/// Colours, sizes and type from design/mock/README.md and the mock's markup.
enum Theme {
    // Colours
    static let text = Color(hex: "#1D1D1F")
    static let secondary = Color(hex: "#5E5E63")
    static let toolbarIcon = Color(hex: "#3A3A3F")
    static let content = Color.white
    static let sidebar = Color(hex: "#ECECEE")
    static let sidebarBorder = Color(hex: "#D9D9DE")
    static let rail = Color(hex: "#F7F7F9")
    static let hairline = Color(hex: "#E3E3E7")
    static let field = Color(hex: "#F0F0F3")
    static let selectedRow = Color(hex: "#D3D3D9")
    static let segmentTrack = Color(hex: "#DCDCE1")
    static let control = Color(hex: "#D0D0D6")
    static let panel = Color(hex: "#FAFAFB")
    static let dashed = Color(hex: "#B9B9C0")
    /// The initials circle in a message's header: "Me" in the Outbox's pane (Outbox.dc.html).
    static let avatar = Color(hex: "#E4E4EA")
    static let accent = Color(hex: "#0A7C86")
    /// The palette's `accentTint`, a tinted accent background (spec section 13): the quit
    /// question's icon square (SendQuit.dc.html, R21). The light value; its dark value, #12393D,
    /// comes with the dark palette.
    static let accentTint = Color(hex: "#E4F2F3")
    static let warningBackground = Color(hex: "#FFF4E0")
    static let warningText = Color(hex: "#5C3A00")
    static let goodBackground = Color(hex: "#E6F4EA")
    static let goodText = Color(hex: "#0B3D1E")
    static let badBackground = Color(hex: "#FDE7E5")
    static let badText = Color(hex: "#7A1410")
    static let nowLine = Color(hex: "#D93025")
    /// The shadow under the send banner, its lines and its notice (MainSending.dc.html: 0 8 24, black at 14%).
    static let bannerShadow = Color.black.opacity(0.14)

    /// Event block colours, keyed by the calendar's account colour.
    static func eventTint(_ baseHex: String) -> (background: Color, text: Color) {
        switch baseHex.uppercased() {
        case "#3B6FE0": (Color(hex: "#DCE6FB"), Color(hex: "#1B3A80"))
        case "#F09A1A": (Color(hex: "#FDE9C8"), Color(hex: "#5C3A00"))
        case "#5B2A86": (Color(hex: "#E9DDF5"), Color(hex: "#46206B"))
        default: (field, text)
        }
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
}

extension Color {
    /// "#RRGGBB"
    init(hex: String) {
        let value = UInt32(hex.trimmingCharacters(in: CharacterSet(charactersIn: "#")), radix: 16) ?? 0
        self.init(
            .sRGB,
            red: Double((value >> 16) & 0xFF) / 255,
            green: Double((value >> 8) & 0xFF) / 255,
            blue: Double(value & 0xFF) / 255)
    }
}

extension NSColor {
    /// "#RRGGBB"
    convenience init(hex: String) {
        let value = UInt32(hex.trimmingCharacters(in: CharacterSet(charactersIn: "#")), radix: 16) ?? 0
        self.init(
            srgbRed: CGFloat((value >> 16) & 0xFF) / 255,
            green: CGFloat((value >> 8) & 0xFF) / 255,
            blue: CGFloat(value & 0xFF) / 255,
            alpha: 1)
    }
}
