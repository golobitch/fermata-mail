import AppKit
import FermataScreens

/// The app's delegate, through SwiftUI's `NSApplicationDelegateAdaptor`. As the app finishes
/// launching, before any window opens, it puts the theme on the app (spec section 13), so no
/// window shows in the wrong appearance first, and keeps it on as the theme changes. The app's
/// `init` can't: SwiftUI hasn't made its application yet, and asking for `NSApplication.shared`
/// there makes a plain NSApplication in place of SwiftUI's own.
final class AppDelegate: NSObject, NSApplicationDelegate {
    /// The preferences the theme comes from, given by `FermataApp.init`, which runs first.
    static var preferences: AppPreferences?
    /// How many windows the app had when the theme was first put on it: none (tests read it).
    private(set) static var windowsWhenThemeWasFirstApplied: Int?
    private var themeApplier: ThemeApplier?

    func applicationWillFinishLaunching(_ notification: Notification) {
        guard let preferences = Self.preferences else { return }
        Self.windowsWhenThemeWasFirstApplied = NSApp.windows.count
        themeApplier = ThemeApplier(preferences: preferences)
    }
}
