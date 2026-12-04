import FermataCore
import Testing
@testable import FermataScreens

struct SendDelayPreferenceTests {
    @Test func choicesMatchTheSpec() {
        #expect(SendDelay.allCases.map(\.rawValue) == Policy.sendDelayChoices)
        #expect(Policy.defaultSendDelay == 10)
        #expect(AppPreferences(store: MemoryPreferenceStore()).sendDelay == .tenSeconds)
    }

    @Test func titlesAndLines() {
        #expect(SendDelay.allCases.map(\.title) == ["Off", "10 seconds", "30 seconds", "1 minute", "2 minutes"])
        #expect(SendDelay.off.settingsLine == "Mail is sent the moment you click Send. There is no undo.")
        #expect(SendDelay.oneMinute.settingsLine
            == "After you click Send, the message waits a minute on this Mac. Until then you can undo it, edit it or send it at once.")
        #expect(SendDelay.allCases.map(\.footerNote)
            == ["sends at once", "undo send 10 s", "undo send 30 s", "undo send 1 min", "undo send 2 min"])
        #expect(SendDelay.allCases.map(\.approvalWait)
            == ["now", "in 10 seconds", "in 30 seconds", "in a minute", "in 2 minutes"])
    }

    @Test func savedAndRead() {
        let store = MemoryPreferenceStore()
        let preferences = AppPreferences(store: store)
        preferences.sendDelay = .thirtySeconds
        #expect(store.string(forKey: "compose.sendDelay") == "30")
        #expect(AppPreferences(store: store).sendDelay == .thirtySeconds)
    }

    @Test func unknownValueReadsAsDefault() {
        for stored in ["45", "x"] {
            let store = MemoryPreferenceStore(["compose.sendDelay": stored])
            #expect(AppPreferences(store: store).sendDelay == .tenSeconds)
        }
    }

    @Test func footerFollowsTheSetting() throws {
        let preferences = AppPreferences(store: MemoryPreferenceStore())
        preferences.sendDelay = .thirtySeconds
        let model = try fixtureModel(preferences: preferences)
        let compose = ComposeModel(draftID: model.screens.composeDraftID, model: model)
        #expect(compose.footerNote == "Draft saved to Work · undo send 30 s")
        withExtendedLifetime(model) {}  // the compose model holds the app model weakly
    }

    @Test func approvalBannerFollowsTheSetting() throws {
        let preferences = AppPreferences(store: MemoryPreferenceStore())
        preferences.sendDelay = .oneMinute
        let model = try fixtureModel(preferences: preferences)
        let approvals = ApprovalsModel(model: model)
        let draft = try #require(approvals.items.first { $0.kindLabel == "Draft reply" }).id
        approvals.approve(draft)
        #expect(approvals.review(for: draft).approvedBanner == "Approved by you. Sending from Work in a minute.")
    }
}
