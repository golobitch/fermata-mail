import FermataCore
import FermataFixtures
import Foundation
import Testing

/// How a thread is split into requests (spec section 15, "Long threads"). The budget is read
/// from the model at run time; the stand-in counts one token a word plus a fixed overhead.
struct SummaryPlanTests {
    typealias Mail = SummaryTestMail

    let prompt = SummaryPrompt(reader: Mail.reader, language: Locale.Language(identifier: "en"), timeZone: Mail.timeZone)

    /// `count` words of English, in sentences of ten and paragraphs of `paragraph` sentences.
    /// Each sentence ends with a tag numbered by its first word ("m0w0.", "m0w10."), so a test
    /// can tell every sentence apart.
    static func words(_ count: Int, tag: String, paragraph: Int = 10) -> String {
        let rest = ["The", "pricing", "page", "needs", "a", "rewrite", "before", "the", "launch"]
        var sentences: [String] = []
        var number = 0
        while number < count {
            let length = min(10, count - number)
            sentences.append((rest.prefix(length - 1) + ["\(tag)\(number)"]).joined(separator: " ") + ".")
            number += length
        }
        return stride(from: 0, to: sentences.count, by: paragraph)
            .map { sentences[$0..<min($0 + paragraph, sentences.count)].joined(separator: " ") }
            .joined(separator: "\n\n")
    }

    private func thread(_ wordCounts: [Int]) -> SummaryText {
        Mail.prepare(wordCounts.enumerated().map { index, count in
            Mail.mail(index.isMultiple(of: 2) ? Mail.hana : Mail.luka, "2026-11-2\(index)T10:00:00+01:00", Self.words(count, tag: "m\(index)w"))
        })
    }

    private func plan(_ text: SummaryText, contextSize: Int, ceiling: Int? = nil) async throws -> (SummaryPlan, StandInSummaryModel) {
        let model = StandInSummaryModel(contextSize: contextSize)
        let budget = min(try await model.contextSize(), ceiling ?? .max)
        return (try await SummaryPlan.make(text.entries, prompt: prompt, model: model, budget: budget), model)
    }

    /// Every request fits its budget, the answer's limit included.
    private func expectFits(_ plan: SummaryPlan, budget: Int, model: StandInSummaryModel, sourceLocation: SourceLocation = #_sourceLocation) async throws {
        for request in plan.requests {
            let limit = request.kind == .part ? Summariser.noteLimit : Summariser.answerLimit
            #expect(try await model.tokenCount(of: request) + limit <= budget, sourceLocation: sourceLocation)
        }
    }

    @Test func fittingThreadIsOneRequest() async throws {
        let (plan, _) = try await plan(thread([120, 80, 60]), contextSize: 4_096)
        #expect(plan.requests.count == 1)
        #expect(plan.requests.first?.kind == .whole)
    }

    @Test func longThreadPacksOldestFirst() async throws {
        let text = thread([300, 300, 300, 300, 300, 300])
        let (plan, model) = try await plan(text, contextSize: 1_024)
        #expect(plan.requests.count > 1)
        #expect(plan.requests.allSatisfy { $0.kind == .part })
        try await expectFits(plan, budget: 1_024, model: model)
        // Every message's words, in order, once.
        let sent = plan.requests.map(\.prompt).joined(separator: "\n\n")
        var position = sent.startIndex
        for index in 0..<6 {
            let range = try #require(sent.range(of: " m\(index)w0.", range: position..<sent.endIndex), "message \(index) in order")
            position = range.upperBound
        }
        #expect(plan.requests[0].instructions.contains("part 1 of \(plan.requests.count)"))
    }

    /// RF-S-4: one message bigger than a request is split inside the message, at paragraphs,
    /// then at sentences, and nothing is lost or sent twice.
    @Test func oversizedMessageSplitsAtParagraphsThenSentences() async throws {
        let report = Self.words(9_000, tag: "r") + "\n\n" + Self.words(1_000, tag: "long", paragraph: 100)
        let text = Mail.prepare([
            Mail.mail(Mail.hana, "2026-11-27T10:00:00+01:00", report),
            Mail.mail(Mail.reader, "2026-11-27T12:00:00+01:00", in: [Mail.sent], "Thanks, I will read the report tonight."),
        ])
        let (plan, model) = try await plan(text, contextSize: 1_024)
        try await expectFits(plan, budget: 1_024, model: model)
        let sent = plan.requests.map(\.prompt).joined(separator: "\n")
        let sentWords = sent.split(whereSeparator: { $0.isWhitespace }).map { $0.trimmingCharacters(in: .punctuationCharacters) }
        for word in ["r0", "r4320", "r8990", "long0", "long550", "long990"] {
            #expect(sentWords.filter { $0 == word }.count == 1, "\(word) sent once")
        }
        // The 1,000-word paragraph is cut between sentences, never inside one.
        for request in plan.requests where request.prompt.contains("long") {
            #expect(request.prompt.hasSuffix("."))
        }
        #expect(sent.contains("Thanks, I will read the report tonight."))
    }

    @Test func budgetComesFromTheModel() async throws {
        let text = thread([600, 600, 600])
        let (roomy, _) = try await plan(text, contextSize: 8_192)
        // Room for one message and its notes a request.
        let (tight, _) = try await plan(text, contextSize: 1_224)
        #expect(roomy.requests.count == 1)
        #expect(tight.requests.count == 3)
    }

    @Test func ceilingOnlyLowers() async throws {
        let text = thread([600, 600, 600])
        #expect(try await plan(text, contextSize: 8_192, ceiling: 1_224).0.requests.count == 3)
        #expect(Summariser.budget(contextSize: 4_096, ceiling: 100_000) == 4_096)
        #expect(Summariser.budget(contextSize: 4_096, ceiling: 1_000) == 1_000)
        #expect(Summariser.budget(contextSize: 4_096, ceiling: nil) == 4_096)
    }
}
