import Foundation

/// Whether the device's model can write a summary now (spec section 15, "When a summary can't be
/// made"). A reason the system gives that Fermata does not know reads as `.noModel`.
public enum SummaryAvailability: Equatable, Sendable {
    case available
    /// The device can't run Apple's model.
    case noModel
    /// Apple Intelligence is turned off in System Settings.
    case turnedOff
    /// The model is still downloading or getting ready.
    case notReady
}

/// Why the model gave no answer. The reasons go to the proof command's output only, never to the
/// card, which shows one fixed line for every failure.
public enum SummaryModelError: Error, Equatable, Sendable {
    case unsupportedLanguage
    /// A guardrail or the model itself declined the request.
    case refused(reason: String)
    /// Anything else: assets gone, a timeout, a rate limit, the context exceeded.
    case failed(reason: String)
}

/// One request to the model: instructions and a prompt, both plain text built by
/// `SummaryPrompt`, so a test can read exactly what the model is given.
public struct SummaryRequest: Sendable, Equatable {
    public enum Kind: Sendable, Equatable {
        /// The whole thread in one request: the answer is the three parts.
        case whole
        /// One part of a long thread: the answer is short notes.
        case part
        /// Notes of the parts, combined: the answer is the three parts.
        case combine
    }

    public let kind: Kind
    public let instructions: String
    public let prompt: String

    public init(kind: Kind, instructions: String, prompt: String) {
        self.kind = kind
        self.instructions = instructions
        self.prompt = prompt
    }
}

/// The model's answer, before `SummaryOutput` cleans it. A `.part` request fills `notes`; the
/// others fill the three parts, any of which may be missing.
public struct SummaryParts: Sendable, Equatable, Codable {
    public var whereItStands: String?
    public var decided: String?
    public var askedOfYou: String?
    public var notes: String?

    public init(whereItStands: String? = nil, decided: String? = nil, askedOfYou: String? = nil, notes: String? = nil) {
        self.whereItStands = whereItStands
        self.decided = decided
        self.askedOfYou = askedOfYou
        self.notes = notes
    }
}

/// The device's language model, as summaries use it (spec section 15). Apple's on-device model
/// in the apps (`OnDeviceSummaryModel`), a stand-in in tests. There is no way to hand the model a
/// tool: it can only return text.
///
/// Every value is read from the system when asked, never kept: the context size and the
/// languages depend on the device and may change while Fermata runs.
public protocol SummaryModel: Sendable {
    /// The model's name for the proof command's output, such as "AFM 3 Core Advanced".
    func name() async -> String
    func availability() async -> SummaryAvailability
    func supports(_ language: Locale.Language) async -> Bool
    /// The languages the model handles, as the system lists them, regions and all: what
    /// Settings › Summaries offers (spec section 15, "Language").
    func languages() async -> Set<Locale.Language>
    /// The most tokens one request may use, the answer included.
    func contextSize() async throws(SummaryModelError) -> Int
    /// What the request costs before the answer: instructions, prompt and the answer's form.
    func tokenCount(of request: SummaryRequest) async throws(SummaryModelError) -> Int
    func respond(to request: SummaryRequest, answerLimit: Int) async throws(SummaryModelError) -> SummaryParts
}
