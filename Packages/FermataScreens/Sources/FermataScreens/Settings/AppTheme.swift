/// The theme (spec section 13): System follows the Mac and changes with it, live; Light and Dark
/// hold, whatever the Mac is set to. The app icon is not part of it: macOS picks its variant from
/// the Mac's own appearance.
public nonisolated enum AppTheme: String, CaseIterable, Hashable, Sendable {
    case system, light, dark

    /// The card's name in Settings › Appearance (Appearance.dc.html).
    public var title: String {
        switch self {
        case .system: "System"
        case .light: "Light"
        case .dark: "Dark"
        }
    }

    /// The line under the card's name.
    public var summary: String {
        switch self {
        case .system: "Follows your Mac, and changes with it."
        case .light: "Always light."
        case .dark: "Always dark."
        }
    }

    /// The note under the three cards.
    public static let settingsNote = "In dark, emails that set no colours of their own are darkened, and designed emails keep "
        + "theirs. Any email can be switched to its original colours from the message."
}
