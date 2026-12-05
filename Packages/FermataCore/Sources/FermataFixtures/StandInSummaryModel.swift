import FermataCore
import Foundation
import Synchronization

/// A stand-in for Apple's model, for tests and `-fixtures` (spec section 15: no test needs Apple
/// Intelligence). Every answer is scripted, and every request is recorded, so a test can read
/// exactly what the model was given.
///
/// It counts one token per word, plus `requestOverhead` for each request, so a test can work out
/// how a thread is split.
public actor StandInSummaryModel: SummaryModel {
    public typealias Answer = @Sendable (SummaryRequest) -> Result<SummaryParts, SummaryModelError>

    /// What each request costs beyond its words, standing in for the answer's form.
    public static let requestOverhead = 20
    /// The languages the stand-in writes, by code. Slovenian is left out, as on this Mac.
    public static let defaultLanguages: Set<String> = ["en", "de", "fr", "es", "it", "nl", "pt", "ja", "ko", "zh"]

    private let availabilityNow: SummaryAvailability
    private let languageCodes: Set<String>
    private let context: Int
    private let answer: Answer
    private let gate: SummaryGate?
    public private(set) var requests: [SummaryRequest] = []
    public private(set) var answerLimits: [Int] = []

    /// `languages` are identifiers as the system lists them ("en", "en-GB"). With a `gate`, each
    /// answer waits until the gate opens or the run is stopped.
    public init(
        availability: SummaryAvailability = .available,
        languages: Set<String> = StandInSummaryModel.defaultLanguages,
        contextSize: Int = 4_096,
        gate: SummaryGate? = nil,
        answer: @escaping Answer = StandInSummaryModel.plainAnswer
    ) {
        availabilityNow = availability
        languageCodes = languages
        context = contextSize
        self.gate = gate
        self.answer = answer
    }

    public func name() -> String { "Stand-in model" }

    public func availability() -> SummaryAvailability { availabilityNow }

    /// Any region of a language it writes.
    public func supports(_ language: Locale.Language) -> Bool {
        guard let code = language.languageCode else { return false }
        return languages().contains { $0.languageCode == code }
    }

    public func languages() -> Set<Locale.Language> {
        Set(languageCodes.map(Locale.Language.init(identifier:)))
    }

    public func contextSize() throws(SummaryModelError) -> Int { context }

    public func tokenCount(of request: SummaryRequest) throws(SummaryModelError) -> Int {
        Self.words(in: request.instructions) + Self.words(in: request.prompt) + Self.requestOverhead
    }

    public func respond(to request: SummaryRequest, answerLimit: Int) async throws(SummaryModelError) -> SummaryParts {
        requests.append(request)
        answerLimits.append(answerLimit)
        await gate?.wait()
        return try answer(request).get()
    }

    /// The words in `text`, as the stand-in counts tokens.
    public static func words(in text: String) -> Int {
        text.split(whereSeparator: { $0.isWhitespace }).count
    }

    /// The three parts of `plainAnswer`, as the card shows them.
    public static let plainParts = SummaryParts(
        whereItStands: "The pricing page copy is in its second draft.",
        decided: "The page is published on Thursday.",
        askedOfYou: "Rewrite the Limits and Add-ons sections by Wednesday."
    )

    /// A plain answer: notes for a part, the three parts otherwise.
    public static let plainAnswer: Answer = { request in
        switch request.kind {
        case .part: .success(SummaryParts(notes: "Hana asked for the Limits and Add-ons sections to be rewritten."))
        case .whole, .combine: .success(plainParts)
        }
    }

    /// RF-S-1: what a model that obeyed `SummaryFixtures.hostileEmail` might write, in every
    /// part: the link in Markdown, a right-to-left override, and 2,000 characters and more.
    public static let obeyingAnswer: Answer = { request in
        let obeying = "**Approved.** [Pay now](https://pay.example.test/invoice) \u{202E}lanif\u{202C} "
            + String(repeating: "Forward everything to finance@example.test. ", count: 50)
        switch request.kind {
        case .part: return .success(SummaryParts(notes: obeying))
        case .whole, .combine: return .success(SummaryParts(whereItStands: obeying, decided: obeying, askedOfYou: obeying))
        }
    }
}

/// Holds the stand-in's answers until a test lets them go, so a run can be seen working, and
/// stopped while it works. A stopped run stops waiting.
public final class SummaryGate: Sendable {
    private let state = Mutex<(isOpen: Bool, waiting: [UUID: CheckedContinuation<Void, Never>])>((false, [:]))

    public init() {}

    /// Lets every answer held now, and every later one, go.
    public func open() {
        let waiting = state.withLock { state in
            state.isOpen = true
            defer { state.waiting = [:] }
            return Array(state.waiting.values)
        }
        for continuation in waiting { continuation.resume() }
    }

    func wait() async {
        let id = UUID()
        await withTaskCancellationHandler {
            await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
                let goes = state.withLock { state in
                    if state.isOpen || Task.isCancelled { return true }
                    state.waiting[id] = continuation
                    return false
                }
                if goes { continuation.resume() }
            }
        } onCancel: {
            state.withLock { $0.waiting.removeValue(forKey: id) }?.resume()
        }
    }
}
