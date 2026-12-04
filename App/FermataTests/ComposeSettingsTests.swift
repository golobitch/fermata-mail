import FermataFixtures
import SwiftUI
import Testing
@testable import Fermata
@testable import FermataScreens

/// Settings › Compose (ComposeSettings.dc.html): the five send delays and the preference they set.
@MainActor
struct ComposeSettingsTests {
    @Test func theSegmentsAreTheFiveDelaysInOrder() {
        #expect(ComposeSettings.segmentTitles == ["Off", "10 seconds", "30 seconds", "1 minute", "2 minutes"])
    }

    @Test func choosingASegmentWritesThePreference() throws {
        let store = MemoryPreferenceStore()
        let model = try AppModel(fixtures: .load(), preferences: AppPreferences(store: store))
        let binding = ComposeSettings.delayBinding(model)
        #expect(binding.wrappedValue == .tenSeconds)

        binding.wrappedValue = .oneMinute
        #expect(model.preferences.sendDelay == .oneMinute)
        #expect(AppPreferences(store: store).sendDelay == .oneMinute)
    }

    @Test func theSampleShowsTheChosenDelaysClock() {
        #expect(SendDelay.allCases.map(ComposeSettings.sampleClock) == ["0:00", "0:10", "0:30", "1:00", "2:00"])
    }
}
