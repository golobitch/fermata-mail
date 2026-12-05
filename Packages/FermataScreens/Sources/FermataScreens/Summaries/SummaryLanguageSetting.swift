import FermataCore
import Foundation
import Observation

/// Settings › Summaries (spec section 15, "Language"; plan, S4b): "Same as the thread", the
/// default, then one entry per language the model on this device handles, read from the model and
/// never written into the code. The choice is a preference like the mail layout: kept in
/// UserDefaults, never in the store, and not synced.
@Observable public final class SummaryLanguageSetting {
    /// One entry of the list: a language, by its code, or Same as the thread.
    public struct Choice: Hashable, Sendable, Identifiable {
        /// The language's code ("en"); nil is Same as the thread.
        public let code: String?

        public init(code: String?) {
            self.code = code
        }

        public static let sameAsTheThread = Choice(code: nil)

        public var id: String { code ?? "" }

        /// "Same as the thread", or the language's name in British English: "German".
        public var title: String {
            guard let language else { return "Same as the thread" }
            return SummaryLanguage.englishName(of: language)
        }

        public var language: Locale.Language? { code.map(Locale.Language.init(identifier:)) }
    }

    @ObservationIgnored private let preferences: AppPreferences
    /// The model's languages, by code, once read.
    private var handled: Set<String>?

    public init(preferences: AppPreferences) {
        self.preferences = preferences
        chosen = Choice(code: preferences.summaryLanguage)
    }

    /// Same as the thread, then the model's languages by name, one per language.
    public var choices: [Choice] {
        [.sameAsTheThread] + (handled ?? []).map(Choice.init(code:)).sorted { $0.title < $1.title }
    }

    /// Saved as soon as it changes.
    public var chosen: Choice {
        didSet { preferences.summaryLanguage = chosen.code }
    }

    /// The chosen language; nil is Same as the thread.
    public var chosenLanguage: Locale.Language? { chosen.language }

    /// The language a summary made now is written in when the thread's language is handled: the
    /// chosen one, or nil for the thread's own when Same as the thread is chosen or the model no
    /// longer handles the chosen language. Until the model's languages are read, the choice stands.
    public var writingLanguage: Locale.Language? {
        guard let code = chosen.code else { return nil }
        if let handled, !handled.contains(code) { return nil }
        return chosen.language
    }

    /// Reads the model's languages: a language is one entry however many regions it is listed in.
    public func load(from model: any SummaryModel) async {
        let languages = await model.languages()
        handled = Set(languages.compactMap { $0.languageCode?.identifier })
    }
}
