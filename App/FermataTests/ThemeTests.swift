import AppKit
import FermataScreens
import Testing
@testable import Fermata

/// The theme reaches every window through `NSApp.appearance` (spec section 13; dark mode plan,
/// call 3): none for System, so windows follow the Mac live, and aqua or dark aqua for Light and
/// Dark. Each test's preferences are in memory, so no test changes the owner's theme, and each
/// puts the app's appearance back as it found it.
struct ThemeTests {
    /// The Mac's own appearance is not changed here (DM4, ruling 3): a window following the app,
    /// with no theme of ours, shows whatever the app shows, and the app shows the Mac's.
    @Test func systemClearsTheAppAppearance() throws {
        let saved = NSApp.appearance
        defer { NSApp.appearance = saved }
        NSApp.appearance = NSAppearance(named: .darkAqua)

        let applier = ThemeApplier(preferences: AppPreferences(store: MemoryPreferenceStore()))

        #expect(NSApp.appearance == nil)
        #expect(makeWindow().effectiveAppearance.name == NSApp.effectiveAppearance.name)
        withExtendedLifetime(applier) {}
    }

    @Test func lightAndDarkSetIt() throws {
        let saved = NSApp.appearance
        defer { NSApp.appearance = saved }
        for (theme, name) in [(AppTheme.light, NSAppearance.Name.aqua), (.dark, .darkAqua), (.light, .aqua)] {
            let preferences = AppPreferences(store: MemoryPreferenceStore(), forcedTheme: theme)
            let applier = ThemeApplier(preferences: preferences)

            #expect(NSApp.appearance?.name == name, "\(theme)")
            let window = makeWindow()
            #expect(window.effectiveAppearance.name == name, "a window follows the app: \(theme)")
            #expect(window.contentView?.effectiveAppearance.name == name, "and so does what is in it: \(theme)")
            withExtendedLifetime(applier) {}
        }
    }

    /// A choice in Settings reaches open windows at once, with no relaunch. The applier here sets
    /// a window rather than the app, so other tests running meanwhile see the app as it was.
    @Test func changeAppliesWithoutRelaunch() async throws {
        let preferences = AppPreferences(store: MemoryPreferenceStore())
        let window = makeWindow()
        let applier = ThemeApplier(preferences: preferences, target: window)
        #expect(window.appearance == nil)

        for (theme, name) in [(AppTheme.dark, NSAppearance.Name?.some(.darkAqua)), (.light, .aqua), (.system, nil), (.dark, .darkAqua)] {
            preferences.theme = theme
            try await waitUntil { window.appearance?.name == name }
            #expect(window.appearance?.name == name, "\(theme)")
        }
        #expect(window.contentView?.effectiveAppearance.name == .darkAqua)
        withExtendedLifetime(applier) {}
    }

    /// Final review, M2: the app is SwiftUI's own application. Asking for `NSApplication.shared`
    /// in the app's `init`, to put the theme on before any window opened, had made it a plain
    /// NSApplication in its place.
    @Test func theApplicationIsSwiftUIsOwn() throws {
        let app = try #require(NSApp)
        #expect(type(of: app) != NSApplication.self, "\(type(of: app))")
    }

    /// M2: the theme is first put on the app as it finishes launching, before any window opens,
    /// so none shows in the wrong appearance first.
    @Test func theThemeIsOnTheAppBeforeAnyWindowOpens() {
        #expect(AppDelegate.windowsWhenThemeWasFirstApplied == 0)
    }

    private func makeWindow() -> NSWindow {
        let frame = NSRect(x: 0, y: 0, width: 200, height: 100)
        let window = NSWindow(contentRect: frame, styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = NSView(frame: frame)
        return window
    }

    /// Lets the main actor run what is queued on it until `condition` holds, for up to a second.
    private func waitUntil(_ condition: () -> Bool) async throws {
        let deadline = ContinuousClock.now + .seconds(1)
        while !condition(), ContinuousClock.now < deadline { try await Task.sleep(for: .milliseconds(5)) }
    }
}
