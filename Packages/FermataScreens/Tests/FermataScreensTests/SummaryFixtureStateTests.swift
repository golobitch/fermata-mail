import FermataCore
import FermataFixtures
import Foundation
import Testing
@testable import FermataScreens

/// `-fixtures` gets the stand-in model, and `-summaryState` decides what it does, so each state
/// of the card can be captured (plan, call 14).
struct SummaryFixtureStateTests {
    private func options(_ values: [String: String]) throws -> LaunchOptions {
        let name = "FermataScreensTests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        for (key, value) in values { defaults.set(value, forKey: key) }
        return LaunchOptions(defaults: defaults, arguments: [])
    }

    private let request = SummaryRequest(kind: .whole, instructions: "Summarise.", prompt: "From: Hana Kos\nThe prices match.")

    @Test func summaryStateOptionIsRead() throws {
        #expect(try options(["summaryState": "language"]).summaryState == .language)
        #expect(try options(["summaryState": "turnedOff"]).summaryState == .turnedOff)
        #expect(try options(["summaryState": "sometimes"]).summaryState == nil)
        #expect(try options([:]).summaryState == nil)
        #expect(SummaryFixtureState.allCases.map(\.rawValue)
            == ["summary", "ready", "working", "noModel", "turnedOff", "notReady", "language", "failed", "injection"])
    }

    @Test func eachStateSetsTheStandIn() async throws {
        #expect(await SummaryFixtureState.noModel.model().availability() == .noModel)
        #expect(await SummaryFixtureState.turnedOff.model().availability() == .turnedOff)
        #expect(await SummaryFixtureState.notReady.model().availability() == .notReady)
        #expect(try await SummaryFixtureState.summary.model().respond(to: request, answerLimit: 300) == StandInSummaryModel.plainParts)
        #expect(try await SummaryFixtureState.injection.model().respond(to: request, answerLimit: 300)
            == StandInSummaryModel.obeyingAnswer(request).get())
        await #expect(throws: SummaryModelError.self) {
            try await SummaryFixtureState.failed.model().respond(to: request, answerLimit: 300)
        }

        let working = SummaryFixtureState.working.model()
        let answer = Task { try await working.respond(to: request, answerLimit: 300) }
        try await Task.sleep(for: .milliseconds(100))
        #expect(await working.requests.count == 1)
        answer.cancel()
        _ = try? await answer.value
    }

    @Test func eachStateShowsItsThread() {
        #expect(SummaryFixtureState.language.thread == SummaryFixtures.slovenianThread)
        #expect(SummaryFixtureState.injection.thread == SummaryFixtures.hostileThread)
        for state in SummaryFixtureState.allCases where ![.language, .injection].contains(state) {
            #expect(state.thread == SummaryFixtures.pricingThread, "\(state)")
        }
        #expect(!SummaryFixtureState.ready.summarisesAtLaunch)
        #expect(SummaryFixtureState.allCases.filter(\.summarisesAtLaunch).count == 8)
    }

    /// Fixture mode reads the app model's own mail and keeps summaries in memory: no store opens.
    @Test func fixtureModeSummarisesTheFixtureMail() async throws {
        let model = try fixtureModel()
        model.startFixtureSummaries(.summary)

        let summaries = try #require(model.summaries)
        #expect(model.navigator.selectedMessageID == SummaryFixtures.pricingLatest)
        #expect(model.navigator.isMessageOpen, "List only shows it opened, as Split shows it in the pane")
        let lines = SummaryCardModel(device: .mac)
        let shown = SummaryCardState.shown(lines.card(StandInSummaryModel.plainParts, covering: 6, of: 6))
        #expect(await eventually { summaries.state(forThreadOf: SummaryFixtures.pricingLatest) == shown })

        summaries.hide(threadOf: SummaryFixtures.pricingLatest)
        #expect(summaries.state(forThreadOf: SummaryFixtures.pricingLatest) == .hidden)
    }

    /// RF-S-1, what `-summaryState injection` puts on screen: the hostile email's card, its parts
    /// the obeying answer as literal characters (the Markdown link and its address kept as typed,
    /// the right-to-left override gone, the cap held). The card draws them with `Text(verbatim:)`;
    /// SwiftUI builds no accessibility tree in a headless test, so the `summary-injection` snapshot
    /// shows that nothing in it is a link.
    @Test func injectionCardHoldsTheAnswerAsLiteralText() async throws {
        let model = try fixtureModel()
        model.startFixtureSummaries(.injection)
        let summaries = try #require(model.summaries)
        let message = try #require(model.navigator.selectedMessageID)
        #expect(model.messages.first { $0.id == message }?.threadID == SummaryFixtures.hostileThread)
        var card: SummaryCard?
        #expect(await eventually {
            if case .shown(let shown) = summaries.state(forThreadOf: message) { card = shown }
            return card != nil
        })
        let rows = try #require(card).rows
        #expect(rows.map(\.label) == ["Where it stands", "Decided", "Asked of you"])
        for row in rows {
            #expect(row.text.hasPrefix("Approved. [Pay now](https://pay.example.test/invoice) "), "\(row.label)")
            #expect(!row.text.unicodeScalars.contains("\u{202E}"), "\(row.label)")
            #expect(row.text.count <= SummaryOutput.characterCap, "\(row.label)")
        }
    }

    @Test func fixtureModeWithoutAStateRunsNothing() async throws {
        let model = try fixtureModel()
        let selected = model.navigator.selectedMessageID
        model.startFixtureSummaries(nil)
        let summaries = try #require(model.summaries)
        #expect(model.navigator.selectedMessageID == selected)
        #expect(summaries.state(forThreadOf: SummaryFixtures.pricingLatest) == .ready)
        // The snapshots script each state, so fixture mode never summarises a thread on opening.
        #expect(model.preferences.summariseOnOpen)
        await summaries.shown(SummaryFixtures.pricingLatest)?.value
        #expect(summaries.state(forThreadOf: SummaryFixtures.pricingLatest) == .ready)
    }

    @Test func storeModeReadsTheStore() throws {
        let test = try TestController()
        let model = try fixtureModel()
        model.syncController = test.controller
        model.startSummaries(device: .mac)
        let summaries = try #require(model.summaries)
        #expect(summaries.state(forThreadOf: UUID()) == .absent)
    }

    /// Store mode summarises on opening as Settings › Summaries says, read at each opening.
    @Test func storeModeFollowsTheSetting() throws {
        let test = try TestController()
        let model = try fixtureModel()
        model.syncController = test.controller
        model.startSummaries(device: .mac)
        let summaries = try #require(model.summaries)
        #expect(summaries.summarisesOnOpen)
        model.preferences.summariseOnOpen = false
        #expect(!summaries.summarisesOnOpen)
    }
}
