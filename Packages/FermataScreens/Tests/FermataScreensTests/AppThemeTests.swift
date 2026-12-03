import Foundation
import Testing
@testable import FermataScreens

/// The theme (spec section 13): System by default, kept in UserDefaults like the Mail layout,
/// never in the store. Every test here uses a memory store or a throwaway suite, never the app's
/// own defaults, so no test changes the owner's theme.
struct AppThemeTests {
    @Test func defaultsToSystem() {
        #expect(AppPreferences(store: MemoryPreferenceStore()).theme == .system)
    }

    @Test func savesTheChoice() {
        let store = MemoryPreferenceStore()
        let preferences = AppPreferences(store: store)
        preferences.theme = .dark
        #expect(store.values[AppPreferences.themeKey] == "dark")
        preferences.theme = .light
        #expect(store.values[AppPreferences.themeKey] == "light")
        #expect(AppPreferences(store: store).theme == .light, "what a relaunch reads")
        #expect(AppPreferences.themeKey == "appearance.theme")
    }

    /// `-theme` shows a theme for one run and leaves the saved choice alone.
    @Test func forcedThemeIsNotSaved() {
        let store = MemoryPreferenceStore([AppPreferences.themeKey: "light"])
        let preferences = AppPreferences(store: store, forcedTheme: .dark)
        #expect(preferences.theme == .dark)
        #expect(store.values[AppPreferences.themeKey] == "light")
        #expect(AppPreferences(store: store).theme == .light, "the next run shows the saved choice")
        preferences.theme = .system
        #expect(store.values[AppPreferences.themeKey] == "system", "a choice made in Settings is still saved")
    }

    @Test func unknownSavedValueIsSystem() {
        let store = MemoryPreferenceStore([AppPreferences.themeKey: "sepia"])
        #expect(AppPreferences(store: store).theme == .system)
    }

    @Test func launchOptionReadsTheme() throws {
        #expect(try options(["theme": "dark"]).theme == .dark)
        #expect(try options(["theme": "light"]).theme == .light)
        #expect(try options(["theme": "system"]).theme == .system)
        #expect(try options(["theme": "dim"]).theme == nil)
        #expect(try options([:]).theme == nil)
    }

    /// Launch options read from a throwaway suite, never the app's own defaults.
    private func options(_ values: [String: String]) throws -> LaunchOptions {
        let name = "FermataScreensTests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        for (key, value) in values { defaults.set(value, forKey: key) }
        return LaunchOptions(defaults: defaults, arguments: [])
    }
}
