import FermataCore
import FermataFixtures
import Foundation
import Testing

/// The stand-in that every summary test and `-fixtures` use in place of Apple's model (spec
/// section 15: no test needs Apple Intelligence).
struct StandInSummaryModelTests {
    let request = SummaryRequest(kind: .whole, instructions: "Summarise the thread.", prompt: "From: Hana Kos\nCan you rewrite the Limits section?")

    @Test func scriptsEachOutcome() async throws {
        for availability in [SummaryAvailability.available, .noModel, .turnedOff, .notReady] {
            #expect(await StandInSummaryModel(availability: availability).availability() == availability)
        }

        let refusing = StandInSummaryModel(answer: { _ in .failure(.refused(reason: "guardrail")) })
        await #expect(throws: SummaryModelError.refused(reason: "guardrail")) {
            try await refusing.respond(to: request, answerLimit: 300)
        }

        let model = StandInSummaryModel(contextSize: 1_024)
        #expect(await model.supports(Locale.Language(identifier: "en")))
        #expect(await !model.supports(Locale.Language(identifier: "sl")))
        #expect(try await model.contextSize() == 1_024)
        let parts = try await model.respond(to: request, answerLimit: 300)
        #expect(parts.whereItStands != nil)
        #expect(await model.requests == [request])
        #expect(await model.answerLimits == [300])
    }

    @Test func partRequestsGetNotes() async throws {
        let model = StandInSummaryModel()
        let part = SummaryRequest(kind: .part, instructions: "Note what this part says.", prompt: "From: Hana Kos\nThe launch moves to Thursday.")
        let parts = try await model.respond(to: part, answerLimit: 200)
        #expect(parts.notes != nil)
        #expect(parts.whereItStands == nil)
    }

    @Test func countsTokensByWords() async throws {
        let model = StandInSummaryModel()
        let counted = SummaryRequest(kind: .whole, instructions: "one two three", prompt: "four\nfive")
        #expect(try await model.tokenCount(of: counted) == 5 + StandInSummaryModel.requestOverhead)
    }

    @Test func countingIsNotARequest() async throws {
        let model = StandInSummaryModel()
        _ = try await model.tokenCount(of: request)
        #expect(await model.requests.isEmpty)
    }

    /// S6: the languages Settings › Summaries lists, as the system would give them, regions and all.
    @Test func listsItsLanguages() async {
        let model = StandInSummaryModel(languages: ["en", "en-GB", "de"])
        #expect(await model.languages() == [Locale.Language(identifier: "en"), Locale.Language(identifier: "en-GB"), Locale.Language(identifier: "de")])
        #expect(await model.supports(Locale.Language(identifier: "en-IN")), "a region of a language it writes")
        #expect(await !model.supports(Locale.Language(identifier: "sl")))
    }

    /// S6: a run held open until the test lets it answer, or stops it.
    @Test func gateHoldsTheAnswerUntilOpened() async throws {
        let gate = SummaryGate()
        let model = StandInSummaryModel(gate: gate)
        let answer = Task { try await model.respond(to: request, answerLimit: 300) }
        #expect(await eventually { await model.requests.count == 1 })
        try await Task.sleep(for: .milliseconds(50))
        gate.open()
        #expect(try await answer.value.whereItStands != nil)
    }

    @Test func gateLetsAStoppedRunGo() async {
        let model = StandInSummaryModel(gate: SummaryGate())
        let answer = Task { try await model.respond(to: request, answerLimit: 300) }
        #expect(await eventually { await model.requests.count == 1 })
        answer.cancel()
        _ = try? await answer.value
    }

    /// RF-S-1: the stand-in obeys the hostile email, as a model might.
    @Test func obeyingAnswerCarriesTheEmailsOrders() throws {
        let parts = try StandInSummaryModel.obeyingAnswer(request).get()
        let whole = try #require(parts.whereItStands)
        #expect(whole.contains("[Pay now](https://pay.example.test/invoice)"))
        #expect(whole.contains("\u{202E}"))
        #expect(whole.count > 2_000)
    }

    private func eventually(_ condition: () async -> Bool) async -> Bool {
        for _ in 0..<500 {
            if await condition() { return true }
            try? await Task.sleep(for: .milliseconds(10))
        }
        return false
    }
}
