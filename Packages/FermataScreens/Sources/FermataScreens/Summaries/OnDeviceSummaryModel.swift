import FermataCore
import Foundation
// The one file in Fermata that imports Foundation Models (`scripts/check.sh`): summaries use
// Apple's on-device model and nothing else (spec section 15).
import FoundationModels

/// Apple's on-device model, as summaries use it (spec section 15).
/// - Only `SystemLanguageModel`: never Private Cloud Compute, never another model.
/// - Each request gets a new session with no tools, so the model can do nothing but return text.
/// - Availability, the context size, the languages and token counts are read from the system at
///   each call, never kept or written into the code.
/// - Default guardrails, and a structured answer (plan, Q7).
public nonisolated struct OnDeviceSummaryModel: SummaryModel {
    private let model = SystemLanguageModel(useCase: .general, guardrails: .default)

    public init() {}

    public func name() async -> String {
        model.variant.displayName
    }

    public func availability() async -> SummaryAvailability {
        Self.summaryAvailability(model.availability)
    }

    public func supports(_ language: Locale.Language) async -> Bool {
        model.supportsLocale(Self.locale(for: language))
    }

    public func languages() async -> Set<Locale.Language> {
        model.supportedLanguages
    }

    public func contextSize() async throws(SummaryModelError) -> Int {
        guard case .available = model.availability else { throw .failed(reason: "the model is not available") }
        return model.contextSize
    }

    public func tokenCount(of request: SummaryRequest) async throws(SummaryModelError) -> Int {
        do {
            let instructions = try await model.tokenCount(for: Instructions(request.instructions))
            let prompt = try await model.tokenCount(for: Prompt(request.prompt))
            let schema = try await model.tokenCount(for: Self.schema(for: request.kind))
            return instructions + prompt + schema
        } catch {
            throw Self.summaryError(error)
        }
    }

    public func respond(to request: SummaryRequest, answerLimit: Int) async throws(SummaryModelError) -> SummaryParts {
        let session = LanguageModelSession(model: model, tools: [], instructions: request.instructions)
        let options = GenerationOptions(maximumResponseTokens: answerLimit)
        do {
            switch request.kind {
            case .part:
                let notes = try await session.respond(to: request.prompt, generating: PartNotes.self, options: options).content
                return SummaryParts(notes: notes.notes)
            case .whole, .combine:
                let answer = try await session.respond(to: request.prompt, generating: ThreadAnswer.self, options: options).content
                return Self.parts(of: answer)
            }
        } catch {
            throw Self.summaryError(error)
        }
    }

    // MARK: Reading the framework's values

    /// `deviceNotEligible`, and any reason the system adds later, read as no model (spec section 15).
    static func summaryAvailability(_ availability: SystemLanguageModel.Availability) -> SummaryAvailability {
        switch availability {
        case .available: .available
        case .unavailable(.appleIntelligenceNotEnabled): .turnedOff
        case .unavailable(.modelNotReady): .notReady
        case .unavailable: .noModel
        }
    }

    static func summaryError(_ error: any Error) -> SummaryModelError {
        switch error {
        case LanguageModelError.guardrailViolation(let violation):
            .refused(reason: "guardrail violation: \(violation.debugDescription)")
        case LanguageModelError.refusal(let refusal):
            .refused(reason: "refusal: \(refusal.debugDescription)")
        case LanguageModelError.unsupportedLanguageOrLocale:
            .unsupportedLanguage
        default:
            .failed(reason: String(describing: error))
        }
    }

    static func locale(for language: Locale.Language) -> Locale {
        Locale(languageCode: language.languageCode, script: language.script, languageRegion: language.region)
    }

    private static func schema(for kind: SummaryRequest.Kind) -> GenerationSchema {
        switch kind {
        case .part: PartNotes.generationSchema
        case .whole, .combine: ThreadAnswer.generationSchema
        }
    }
}

extension OnDeviceSummaryModel {
    /// The card's parts. A part the model said has nothing behind it is left out, whatever it
    /// wrote there: the spec leaves a part out when the thread gives nothing for it (section 15),
    /// and a small model tends to fill it with "No decision was made".
    static func parts(of answer: ThreadAnswer) -> SummaryParts {
        SummaryParts(
            whereItStands: answer.whereItStands,
            decided: answer.agreedOnSomething ? answer.decided : nil,
            askedOfYou: answer.askedSomethingOfReader ? answer.askedOfYou : nil)
    }
}

/// The answer to a whole or combining request: the card's three parts (spec section 15). The
/// model writes the properties in this order, so it says whether anything was agreed, or is asked
/// of the reader, before it writes that part.
@Generable
nonisolated struct ThreadAnswer {
    @Guide(description: "What the thread is about in a few words, then where the matter stands after the last message. One or two short sentences.")
    var whereItStands: String?
    @Guide(description: "Whether the people in the thread agreed on anything.")
    var agreedOnSomething: Bool
    @Guide(description: "What the people in the thread agreed. One or two sentences. Leave it out if nothing was agreed.")
    var decided: String?
    @Guide(description: "Whether someone in the thread wants something from the reader.")
    var askedSomethingOfReader: Bool
    @Guide(description: "What someone wants from the reader, saying what it is, and by when if the thread says. One or two sentences. Leave it out if nothing is asked of the reader.")
    var askedOfYou: String?
}

/// The answer to one part of a long thread: short notes, combined later.
@Generable
nonisolated struct PartNotes {
    @Guide(description: "Short notes on this part that make sense without the messages: what it is about, what happened, what was agreed, every question with what it asks and its choices, and what was asked of whom, with any dates.")
    var notes: String
}
