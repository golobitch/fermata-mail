import AppKit
import FermataScreens
import Observation

/// Puts the theme (spec section 13) on the app, and again whenever it changes, so every open
/// window follows at once with no relaunch (dark mode plan, call 3). One assignment to
/// `NSApp.appearance` reaches every window, sheet, menu, panel and alert, SwiftUI and AppKit
/// alike. System sets none, so the app follows the Mac live with no code of ours. The Dock icon
/// is not affected: macOS picks its variant from the Mac's own appearance.
final class ThemeApplier {
    private let preferences: AppPreferences
    /// The app; a test passes a window, so the app's appearance stays as it was.
    private let target: NSAppearanceCustomization

    init(preferences: AppPreferences, target: NSAppearanceCustomization = NSApplication.shared) {
        self.preferences = preferences
        self.target = target
        follow()
    }

    /// None for System, aqua for Light, dark aqua for Dark.
    static func appearance(for theme: AppTheme) -> NSAppearance? {
        switch theme {
        case .system: nil
        case .light: NSAppearance(named: .aqua)
        case .dark: NSAppearance(named: .darkAqua)
        }
    }

    /// Applies the theme now, and once more after each change. Observation calls back just
    /// before the change lands, so the new theme is read on the next turn of the main actor.
    private func follow() {
        withObservationTracking {
            target.appearance = Self.appearance(for: preferences.theme)
        } onChange: { [weak self] in
            Task { @MainActor in self?.follow() }
        }
    }
}
