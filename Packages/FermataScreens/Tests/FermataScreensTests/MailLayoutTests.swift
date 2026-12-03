import FermataCore
import Foundation
import Testing
@testable import FermataScreens

/// The Mail layout preference (spec section 9, decided by the owner on 2026-12-03): Split by
/// default, kept in UserDefaults, never in the store. Every test here uses a memory store or a
/// throwaway suite, never the app's own defaults.
struct MailLayoutPreferenceTests {
    @Test func splitIsTheDefault() {
        #expect(AppPreferences(store: MemoryPreferenceStore()).mailLayout == .split)
    }

    @Test func savedChoiceIsReadBack() {
        let store = MemoryPreferenceStore([AppPreferences.mailLayoutKey: "list"])
        #expect(AppPreferences(store: store).mailLayout == .list)
    }

    @Test func unknownSavedValueFallsBackToSplit() {
        let store = MemoryPreferenceStore([AppPreferences.mailLayoutKey: "columns"])
        #expect(AppPreferences(store: store).mailLayout == .split)
    }

    @Test func choosingSavesAtOnce() {
        let store = MemoryPreferenceStore()
        let preferences = AppPreferences(store: store)
        preferences.mailLayout = .list
        #expect(store.values[AppPreferences.mailLayoutKey] == "list")
        preferences.mailLayout = .split
        #expect(store.values[AppPreferences.mailLayoutKey] == "split")
        #expect(AppPreferences(store: store).mailLayout == .split, "what a relaunch reads")
    }

    /// `-mailLayout` shows a layout for one run and leaves the saved choice alone.
    @Test func forcedLayoutWinsAndIsNotSaved() {
        let store = MemoryPreferenceStore([AppPreferences.mailLayoutKey: "split"])
        let preferences = AppPreferences(store: store, forcedMailLayout: .list)
        #expect(preferences.mailLayout == .list)
        #expect(store.values[AppPreferences.mailLayoutKey] == "split")
        preferences.mailLayout = .split
        #expect(store.values[AppPreferences.mailLayoutKey] == "split", "a choice made in Settings is still saved")
    }

    @Test func userDefaultsStoreRoundTrips() throws {
        let name = "FermataScreensTests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }

        let preferences = AppPreferences(store: UserDefaultsPreferenceStore(defaults))
        #expect(preferences.mailLayout == .split)
        preferences.mailLayout = .list
        #expect(defaults.string(forKey: AppPreferences.mailLayoutKey) == "list")
        #expect(AppPreferences(store: UserDefaultsPreferenceStore(defaults)).mailLayout == .list)
    }

    @Test func appModelKeepsItsPreferencesInMemoryUnlessGivenAStore() throws {
        let store = MemoryPreferenceStore()
        let model = try fixtureModel(preferences: AppPreferences(store: store))
        model.mailLayout = .list
        #expect(store.values[AppPreferences.mailLayoutKey] == "list")
        #expect(try fixtureModel().mailLayout == .split)
    }

    /// Switching layouts starts the new one at its list, keeping the selection.
    @Test func changingTheLayoutClosesAnOpenMessage() throws {
        let model = try fixtureModel()
        model.mailLayout = .list
        model.navigator.openMessage(FixtureIDs.lukaMessage)
        model.mailLayout = .split
        #expect(!model.navigator.isMessageOpen)
        #expect(model.navigator.selectedMessageID == FixtureIDs.lukaMessage)
    }

    @Test func cardsSayWhatTheMockSays() {
        #expect(MailLayout.allCases.map(\.title) == ["Split", "List only"])
        #expect(MailLayout.split.summary == "The list beside the open email. Each email shows its sender, subject and first line.")
        #expect(MailLayout.list.summary == "One line per email, so more fit on screen. Opening an email takes the place of the list.")
        #expect(MailLayout.split.settingsNote == "Applies to every mailbox. The Today rail stays on the right in both layouts.")
        #expect(MailLayout.list.settingsNote.hasSuffix("Back to mail now opens the list."))
    }
}

struct LaunchOptionsTests {
    private func options(_ values: [String: String]) throws -> LaunchOptions {
        let name = "FermataScreensTests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        for (key, value) in values { defaults.set(value, forKey: key) }
        return LaunchOptions(defaults: defaults, arguments: [])
    }

    @Test func mailLayoutOptionForcesALayout() throws {
        #expect(try options(["mailLayout": "list"]).mailLayout == .list)
        #expect(try options(["mailLayout": "split"]).mailLayout == .split)
        #expect(try options(["mailLayout": "wide"]).mailLayout == nil)
        #expect(try options([:]).mailLayout == nil)
    }
}
