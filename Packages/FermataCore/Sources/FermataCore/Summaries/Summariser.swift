import Foundation

/// Why a summary can't be made: one line in place of the card (spec section 15).
public enum SummaryDecline: Sendable, Equatable {
    case noModel, turnedOff, notReady
    case language(Locale.Language)
    /// The model failed or refused, or the thread's language can't be told.
    case failed
}

public enum SummaryOutcome: Sendable, Equatable {
    /// The cleaned parts, the messages they cover, and the language they are written in.
    case summary(SummaryParts, covering: [UUID], writtenIn: Locale.Language)
    case declined(SummaryDecline)
}

/// What happened on the way to the outcome, for the proof command's output only.
public struct SummaryTrace: Sendable, Equatable {
    public struct Step: Sendable, Equatable {
        public let request: SummaryRequest
        public let tokens: Int
        public let duration: Duration
        public let answer: SummaryParts?
        public let error: SummaryModelError?
    }

    public var modelName: String?
    /// The thread's main language.
    public var language: Locale.Language?
    /// The language the requests asked for.
    public var writtenIn: Locale.Language?
    public var contextSize: Int?
    public var budget: Int?
    public var steps: [Step] = []
}

public struct SummaryRun: Sendable, Equatable {
    public let outcome: SummaryOutcome
    public let trace: SummaryTrace
}

/// From a prepared thread to one summary, or one reason it can't be made (spec section 15):
/// availability, then the language, then the plan, the requests and the combining, then the
/// cleaning. One failed request fails the whole run, and nothing is retried.
public struct Summariser: Sendable {
    /// The longest answer to a whole or combining request, in tokens: Fermata's own number.
    public static let answerLimit = 300
    /// The longest notes on one part, in tokens: Fermata's own number. Notes must carry every
    /// question with its choices, and at 200 a report's first part was cut off mid-sentence.
    public static let noteLimit = 400

    private let model: any SummaryModel
    private let budgetCeiling: Int?
    private let timeZone: TimeZone

    /// `budgetCeiling` only ever lowers the budget the model gives (the proof's `--budget`).
    public init(model: any SummaryModel, budgetCeiling: Int? = nil, timeZone: TimeZone = .current) {
        self.model = model
        self.budgetCeiling = budgetCeiling
        self.timeZone = timeZone
    }

    public static func budget(contextSize: Int, ceiling: Int?) -> Int {
        min(contextSize, ceiling ?? contextSize)
    }

    /// `chosen` is the language chosen for summaries; nil is "Same as the thread". A thread in a
    /// language the model doesn't handle is declined whatever is chosen, and a chosen language
    /// the model doesn't handle gives way to the thread's.
    public func summarise(_ text: SummaryText, reader: EmailAddress, writingIn chosen: Locale.Language? = nil) async -> SummaryRun {
        var trace = SummaryTrace()
        trace.modelName = await model.name()
        switch await model.availability() {
        case .available: break
        case .noModel: return SummaryRun(outcome: .declined(.noModel), trace: trace)
        case .turnedOff: return SummaryRun(outcome: .declined(.turnedOff), trace: trace)
        case .notReady: return SummaryRun(outcome: .declined(.notReady), trace: trace)
        }
        guard let language = SummaryLanguage.main(of: text) else {
            return SummaryRun(outcome: .declined(.failed), trace: trace)
        }
        trace.language = language
        guard await model.supports(language) else {
            return SummaryRun(outcome: .declined(.language(language)), trace: trace)
        }

        var writtenIn = language
        if let chosen, await model.supports(chosen) { writtenIn = chosen }
        trace.writtenIn = writtenIn

        let prompt = SummaryPrompt(reader: reader, language: writtenIn, timeZone: timeZone)
        do {
            let contextSize = try await model.contextSize()
            let budget = Self.budget(contextSize: contextSize, ceiling: budgetCeiling)
            trace.contextSize = contextSize
            trace.budget = budget

            let plan = try await SummaryPlan.make(text.entries, prompt: prompt, model: model, budget: budget)
            let answer: SummaryParts
            if plan.isWhole {
                answer = try await ask(plan.requests[0], limit: Self.answerLimit, trace: &trace)
            } else {
                var notes: [String] = []
                for request in plan.requests {
                    notes.append(try await ask(request, limit: Self.noteLimit, trace: &trace).notes ?? "")
                }
                answer = try await combine(notes, prompt: prompt, budget: budget, trace: &trace)
            }
            guard let parts = SummaryOutput.clean(answer, language: writtenIn) else {
                return SummaryRun(outcome: .declined(.failed), trace: trace)
            }
            return SummaryRun(outcome: .summary(parts, covering: text.covered, writtenIn: writtenIn), trace: trace)
        } catch .unsupportedLanguage {
            return SummaryRun(outcome: .declined(.language(language)), trace: trace)
        } catch {
            return SummaryRun(outcome: .declined(.failed), trace: trace)
        }
    }

    /// The notes, oldest first, into one summary. Notes too long for one request are shortened
    /// in groups first, and the groups again, until they fit.
    private func combine(_ notes: [String], prompt: SummaryPrompt, budget: Int, trace: inout SummaryTrace) async throws(SummaryModelError) -> SummaryParts {
        var notes = notes
        while true {
            let request = prompt.combine(notes)
            if try await SummaryPlan.fits(request, limit: Self.answerLimit, model: model, budget: budget) {
                return try await ask(request, limit: Self.answerLimit, trace: &trace)
            }
            let groups = try await groupsThatFit(notes, prompt: prompt, budget: budget)
            guard groups.count < notes.count else { throw .failed(reason: "the notes of the parts don't fit in a request") }
            var shorter: [String] = []
            for (index, group) in groups.enumerated() {
                let request = prompt.shorten(group, number: index + 1, of: groups.count)
                shorter.append(try await ask(request, limit: Self.noteLimit, trace: &trace).notes ?? "")
            }
            notes = shorter
        }
    }

    private func groupsThatFit(_ notes: [String], prompt: SummaryPrompt, budget: Int) async throws(SummaryModelError) -> [[String]] {
        var groups: [[String]] = []
        var current: [String] = []
        for note in notes {
            let candidate = prompt.shorten(current + [note], number: 999, of: 999)
            let fits = try await SummaryPlan.fits(candidate, limit: Self.noteLimit, model: model, budget: budget)
            if current.isEmpty || fits {
                current.append(note)
            } else {
                groups.append(current)
                current = [note]
            }
        }
        if !current.isEmpty { groups.append(current) }
        return groups
    }

    private func ask(_ request: SummaryRequest, limit: Int, trace: inout SummaryTrace) async throws(SummaryModelError) -> SummaryParts {
        let tokens = try await model.tokenCount(of: request)
        let clock = ContinuousClock()
        let start = clock.now
        do {
            let answer = try await model.respond(to: request, answerLimit: limit)
            trace.steps.append(.init(request: request, tokens: tokens, duration: clock.now - start, answer: answer, error: nil))
            return answer
        } catch {
            trace.steps.append(.init(request: request, tokens: tokens, duration: clock.now - start, answer: nil, error: error))
            throw error
        }
    }
}
