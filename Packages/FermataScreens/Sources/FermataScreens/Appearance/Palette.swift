import Foundation

/// One colour of the palette (spec section 13, "The palette"): a name, and its value in each
/// appearance. Views, AppKit cells and the stylesheet for message bodies name a colour; the
/// app turns it into `Color` and `NSColor`, resolved by the appearance it is drawn in.
public nonisolated struct PaletteColour: Hashable, Sendable {
    public let name: String
    public let light: RGBA
    public let dark: RGBA

    /// Values as the table writes them: `#RRGGBB`, or `#RRGGBBAA` for a colour drawn over what
    /// lies beneath it.
    init(_ name: String, light: String, dark: String) {
        self.name = name
        self.light = RGBA(hexDigits: light.dropFirst())!
        self.dark = RGBA(hexDigits: dark.dropFirst())!
    }
}

/// Light or dark: the appearance a colour is drawn in, which picks a palette colour's value and
/// steers the rules for account colours and event blocks.
public nonisolated enum Appearance: Hashable, Sendable {
    case light, dark
}

public nonisolated extension PaletteColour {
    /// The value drawn in `appearance`.
    func value(in appearance: Appearance) -> RGBA {
        switch appearance {
        case .light: light
        case .dark: dark
        }
    }
}

/// The table in spec section 13, row for row, light and dark; `PaletteTests` holds the two equal.
public nonisolated extension PaletteColour {
    static let content = PaletteColour("content", light: "#FFFFFF", dark: "#1C1C1E")
    static let sidebar = PaletteColour("sidebar", light: "#ECECEE", dark: "#262628")
    static let sidebarBorder = PaletteColour("sidebarBorder", light: "#D9D9DE", dark: "#38383B")
    static let rail = PaletteColour("rail", light: "#F7F7F9", dark: "#232325")
    static let panel = PaletteColour("panel", light: "#FAFAFB", dark: "#222224")
    static let elevated = PaletteColour("elevated", light: "#FFFFFF", dark: "#2C2C2F")
    static let field = PaletteColour("field", light: "#F0F0F3", dark: "#343437")
    static let hairline = PaletteColour("hairline", light: "#E3E3E7", dark: "#323235")
    static let hourLine = PaletteColour("hourLine", light: "#E9E9ED", dark: "#2C2C2F")
    static let weekend = PaletteColour("weekend", light: "#ECECEE73", dark: "#FFFFFF09")
    static let control = PaletteColour("control", light: "#D0D0D6", dark: "#48484C")
    static let dashed = PaletteColour("dashed", light: "#B9B9C0", dark: "#5A5A60")
    static let ring = PaletteColour("ring", light: "#8E8E96", dark: "#7A7A82")
    static let selectedRow = PaletteColour("selectedRow", light: "#D3D3D9", dark: "#3C3C40")
    static let avatar = PaletteColour("avatar", light: "#E4E4EA", dark: "#3A3A3E")
    static let pressed = PaletteColour("pressed", light: "#E4E4EA", dark: "#3A3A3E")
    static let segmentTrack = PaletteColour("segmentTrack", light: "#DCDCE1", dark: "#141416")
    static let segmentPill = PaletteColour("segmentPill", light: "#FFFFFF", dark: "#48484C")
    static let segmentShadow = PaletteColour("segmentShadow", light: "#0000001F", dark: "#00000080")
    static let text = PaletteColour("text", light: "#1D1D1F", dark: "#F2F2F4")
    static let secondary = PaletteColour("secondary", light: "#5B5B60", dark: "#A6A6AD")
    static let toolbarIcon = PaletteColour("toolbarIcon", light: "#3A3A3F", dark: "#C9C9CF")
    static let accent = PaletteColour("accent", light: "#0A7C86", dark: "#0A7C86")
    static let accentText = PaletteColour("accentText", light: "#0A7983", dark: "#30B4C0")
    static let accentTint = PaletteColour("accentTint", light: "#E4F2F3", dark: "#12393D")
    static let chipOnSelection = PaletteColour("chipOnSelection", light: "#FFFFFF", dark: "#075A62")
    static let onAccent = PaletteColour("onAccent", light: "#FFFFFF", dark: "#FFFFFF")
    static let warningBackground = PaletteColour("warningBackground", light: "#FFF4E0", dark: "#3A2E14")
    static let warningText = PaletteColour("warningText", light: "#5C3A00", dark: "#F5C97A")
    static let goodBackground = PaletteColour("goodBackground", light: "#E6F4EA", dark: "#173A25")
    static let goodText = PaletteColour("goodText", light: "#0B3D1E", dark: "#9DDCB4")
    static let badBackground = PaletteColour("badBackground", light: "#FDE7E5", dark: "#44201C")
    static let badText = PaletteColour("badText", light: "#7A1410", dark: "#FFB4AB")
    static let errorText = PaletteColour("errorText", light: "#B3261E", dark: "#FF8A80")
    static let allowedText = PaletteColour("allowedText", light: "#1F7A4D", dark: "#5DC98F")
    static let nowLine = PaletteColour("nowLine", light: "#D93025", dark: "#FF6B5E")
    static let accountBlue = PaletteColour("accountBlue", light: "#3B6FE0", dark: "#6C96F2")
    static let accountOrange = PaletteColour("accountOrange", light: "#F09A1A", dark: "#F09A1A")
    static let accountPurple = PaletteColour("accountPurple", light: "#5B2A86", dark: "#A77BD6")
    static let eventBlue = PaletteColour("eventBlue", light: "#DCE6FB", dark: "#1F2F52")
    static let eventBlueText = PaletteColour("eventBlueText", light: "#1B3A80", dark: "#BFD2FF")
    static let eventOrange = PaletteColour("eventOrange", light: "#FDE9C8", dark: "#44321A")
    static let eventOrangeText = PaletteColour("eventOrangeText", light: "#5C3A00", dark: "#F5C97A")
    static let eventPurple = PaletteColour("eventPurple", light: "#E9DDF5", dark: "#36264A")
    static let eventPurpleText = PaletteColour("eventPurpleText", light: "#46206B", dark: "#DCC4F5")
    static let sketchMid = PaletteColour("sketchMid", light: "#B9B9C0", dark: "#6A6A70")
    static let sketchFaint = PaletteColour("sketchFaint", light: "#C9C9D0", dark: "#4A4A4F")
    static let sketchSoft = PaletteColour("sketchSoft", light: "#DCDCE1", dark: "#4A4A4F")
    static let imageBox = PaletteColour("imageBox", light: "#F2F2F4", dark: "#2C2C2F")
    static let imageBoxEdge = PaletteColour("imageBoxEdge", light: "#E2E2E6", dark: "#3A3A3E")
    static let imageBoxText = PaletteColour("imageBoxText", light: "#6E6E72", dark: "#A6A6AD")
}

/// A foreground the app draws on a background, as text or as a mark (an icon, an outline, a dot).
/// `ContrastTests` holds each to 4.5:1 for text and 3:1 for a mark, in both appearances.
public nonisolated struct PalettePair: Hashable, Sendable {
    public enum Drawn: Hashable, Sendable { case text, mark }

    public let foreground: PaletteColour
    public let background: PaletteColour
    public let drawn: Drawn

    init(_ foreground: PaletteColour, on background: PaletteColour, as drawn: Drawn) {
        self.foreground = foreground
        self.background = background
        self.drawn = drawn
    }
}

public nonisolated enum Palette {
    /// Every colour, in the table's order.
    public static let all: [PaletteColour] = [
        .content, .sidebar, .sidebarBorder, .rail, .panel, .elevated, .field, .hairline, .hourLine, .weekend,
        .control, .dashed, .ring, .selectedRow, .avatar, .pressed, .segmentTrack, .segmentPill, .segmentShadow,
        .text, .secondary, .toolbarIcon, .accent, .accentText, .accentTint, .chipOnSelection, .onAccent,
        .warningBackground, .warningText, .goodBackground, .goodText, .badBackground, .badText, .errorText,
        .allowedText, .nowLine, .accountBlue, .accountOrange, .accountPurple, .eventBlue, .eventBlueText,
        .eventOrange, .eventOrangeText, .eventPurple, .eventPurpleText, .sketchMid, .sketchFaint, .sketchSoft,
        .imageBox, .imageBoxEdge, .imageBoxText
    ]

    /// Every foreground the app draws on each background, from what the views draw. One entry for
    /// each foreground and background: `.text` if it is drawn as text anywhere, else `.mark` (an
    /// icon, a ring, a line). Edges that only part one surface from another (`hairline`,
    /// `control`, `dashed`, `sidebarBorder`, `hourLine`), the shadow and the drawings on the
    /// Appearance cards are not listed. `weekend` lies over `content`.
    public static let pairs: [PalettePair] = [
        PalettePair(.text, on: .content, as: .text),
        PalettePair(.secondary, on: .content, as: .text),
        PalettePair(.toolbarIcon, on: .content, as: .text),
        PalettePair(.accentText, on: .content, as: .text),
        PalettePair(.errorText, on: .content, as: .text),
        PalettePair(.nowLine, on: .content, as: .mark),
        PalettePair(.ring, on: .content, as: .mark),

        PalettePair(.text, on: .sidebar, as: .text),
        PalettePair(.secondary, on: .sidebar, as: .text),
        PalettePair(.accentText, on: .sidebar, as: .mark),

        PalettePair(.text, on: .rail, as: .text),
        PalettePair(.secondary, on: .rail, as: .text),
        PalettePair(.toolbarIcon, on: .rail, as: .text),
        PalettePair(.errorText, on: .rail, as: .text),
        PalettePair(.accentText, on: .rail, as: .mark),
        PalettePair(.ring, on: .rail, as: .mark),
        PalettePair(.allowedText, on: .rail, as: .mark),

        PalettePair(.text, on: .panel, as: .text),
        PalettePair(.secondary, on: .panel, as: .text),
        PalettePair(.accentText, on: .panel, as: .mark),
        PalettePair(.goodText, on: .panel, as: .mark),

        PalettePair(.text, on: .elevated, as: .text),
        PalettePair(.secondary, on: .elevated, as: .text),
        PalettePair(.accentText, on: .elevated, as: .text),
        PalettePair(.ring, on: .elevated, as: .mark),

        PalettePair(.text, on: .field, as: .text),
        PalettePair(.secondary, on: .field, as: .text),
        PalettePair(.accentText, on: .field, as: .text),

        PalettePair(.text, on: .selectedRow, as: .text),
        PalettePair(.secondary, on: .selectedRow, as: .text),
        PalettePair(.accentText, on: .selectedRow, as: .mark),

        PalettePair(.text, on: .avatar, as: .text),
        PalettePair(.text, on: .pressed, as: .text),
        PalettePair(.text, on: .segmentTrack, as: .text),
        PalettePair(.secondary, on: .segmentTrack, as: .text),
        PalettePair(.text, on: .segmentPill, as: .text),
        PalettePair(.onAccent, on: .accent, as: .text),
        PalettePair(.text, on: .chipOnSelection, as: .text),
        PalettePair(.accentText, on: .accentTint, as: .mark),
        PalettePair(.content, on: .text, as: .text),

        PalettePair(.warningText, on: .warningBackground, as: .text),
        PalettePair(.goodText, on: .goodBackground, as: .text),
        PalettePair(.badText, on: .badBackground, as: .text),
        PalettePair(.eventBlueText, on: .eventBlue, as: .text),
        PalettePair(.eventOrangeText, on: .eventOrange, as: .text),
        PalettePair(.eventPurpleText, on: .eventPurple, as: .text),

        PalettePair(.nowLine, on: .weekend, as: .mark),
        PalettePair(.accentText, on: .weekend, as: .mark),
        PalettePair(.ring, on: .weekend, as: .mark),

        PalettePair(.imageBoxText, on: .imageBox, as: .text)
    ]
}
