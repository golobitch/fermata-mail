import FermataCore
import Foundation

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
    private let languages: Set<String>
    private let context: Int
    private let answer: Answer
    public private(set) var requests: [SummaryRequest] = []
    public private(set) var answerLimits: [Int] = []

    public init(
        availability: SummaryAvailability = .available,
        languages: Set<String> = StandInSummaryModel.defaultLanguages,
        contextSize: Int = 4_096,
        answer: @escaping Answer = StandInSummaryModel.plainAnswer
    ) {
        availabilityNow = availability
        self.languages = languages
        context = contextSize
        self.answer = answer
    }

    public func name() -> String { "Stand-in model" }

    public func availability() -> SummaryAvailability { availabilityNow }

    public func supports(_ language: Locale.Language) -> Bool {
        language.languageCode.map { languages.contains($0.identifier) } ?? false
    }

    public func contextSize() throws(SummaryModelError) -> Int { context }

    public func tokenCount(of request: SummaryRequest) throws(SummaryModelError) -> Int {
        Self.words(in: request.instructions) + Self.words(in: request.prompt) + Self.requestOverhead
    }

    public func respond(to request: SummaryRequest, answerLimit: Int) throws(SummaryModelError) -> SummaryParts {
        requests.append(request)
        answerLimits.append(answerLimit)
        return try answer(request).get()
    }

    /// The words in `text`, as the stand-in counts tokens.
    public static func words(in text: String) -> Int {
        text.split(whereSeparator: { $0.isWhitespace }).count
    }

    /// A plain answer: notes for a part, the three parts otherwise.
    public static let plainAnswer: Answer = { request in
        switch request.kind {
        case .part:
            .success(SummaryParts(notes: "Hana asked for the Limits and Add-ons sections to be rewritten."))
        case .whole, .combine:
            .success(SummaryParts(
                whereItStands: "The pricing page copy is in its second draft.",
                decided: "The page is published on Thursday.",
                askedOfYou: "Rewrite the Limits and Add-ons sections by Wednesday."
            ))
        }
    }
}
