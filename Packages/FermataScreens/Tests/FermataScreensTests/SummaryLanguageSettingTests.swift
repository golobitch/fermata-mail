import FermataCore
import FermataFixtures
import Foundation
import Testing
@testable import FermataScreens

/// Settings › Summaries (spec section 15, "Language"; plan, S4b): "Same as the thread", then one
/// entry per language the model handles, read from the model; the choice kept in UserDefaults.
struct SummaryLanguageSettingTests {
    private func setting(_ store: MemoryPreferenceStore = MemoryPreferenceStore()) -> SummaryLanguageSetting {
        SummaryLanguageSetting(preferences: AppPreferences(store: store))
    }

    @Test func choicesAreSameAsTheThreadThenTheModelsLanguages() async {
        let setting = setting()
        #expect(setting.choices == [.sameAsTheThread], "before the model is read")
        await setting.load(from: StandInSummaryModel(languages: ["it", "en", "de"]))
        #expect(setting.choices.map(\.title) == ["Same as the thread", "English", "German", "Italian"])
        #expect(setting.choices.map(\.code) == [nil, "en", "de", "it"])
    }

    /// Section 15: a language is one entry however many regions the model lists for it.
    @Test func oneChoicePerLanguage() async {
        let setting = setting()
        await setting.load(from: StandInSummaryModel(languages: ["en", "en-GB", "en-IN", "de", "de-CH"]))
        #expect(setting.choices.map(\.title) == ["Same as the thread", "English", "German"])
    }

    @Test func sameAsTheThreadByDefault() {
        let setting = setting()
        #expect(setting.chosen == .sameAsTheThread)
        #expect(setting.chosen.title == "Same as the thread")
        #expect(setting.chosenLanguage == nil)
    }

    @Test func choiceIsKeptBetweenLaunches() {
        let store = MemoryPreferenceStore()
        let first = setting(store)
        first.chosen = .init(code: "de")
        #expect(store.values["summaries.language"] == "de")

        let relaunched = setting(store)
        #expect(relaunched.chosen == .init(code: "de"))
        #expect(relaunched.chosen.title == "German")
        #expect(relaunched.chosenLanguage?.languageCode == "de")

        relaunched.chosen = .sameAsTheThread
        #expect(setting(store).chosen == .sameAsTheThread)
    }

    /// Section 15: a chosen language the model no longer handles gives way to the thread's.
    @Test func chosenLanguageTheModelDoesntHandleIsNotUsed() async {
        let setting = setting()
        setting.chosen = .init(code: "fi")
        #expect(setting.writingLanguage?.languageCode == "fi", "until the model's languages are read, the choice stands")
        await setting.load(from: StandInSummaryModel(languages: ["en", "de"]))
        #expect(setting.chosen == .init(code: "fi"), "the choice itself is kept")
        #expect(setting.writingLanguage == nil)
    }
}

/// Settings › Summaries, "Summarise when a thread opens" (the owner, 2026-12-05): on unless turned
/// off, kept in UserDefaults like the language.
struct SummariseOnOpenPreferenceTests {
    @Test func onByDefault() {
        #expect(AppPreferences(store: MemoryPreferenceStore()).summariseOnOpen)
    }

    @Test func keptBetweenLaunches() {
        let store = MemoryPreferenceStore()
        AppPreferences(store: store).summariseOnOpen = false
        #expect(store.string(forKey: "summaries.onOpen") == "off")
        #expect(!AppPreferences(store: store).summariseOnOpen)
        AppPreferences(store: store).summariseOnOpen = true
        #expect(store.string(forKey: "summaries.onOpen") == "on")
        #expect(AppPreferences(store: store).summariseOnOpen)
    }

    @Test func unknownValueReadsAsOn() {
        #expect(AppPreferences(store: MemoryPreferenceStore(["summaries.onOpen": "x"])).summariseOnOpen)
    }
}
