import Foundation
import NaturalLanguage

/// The thread's main language, worked out on the device (spec section 15, "Language").
public enum SummaryLanguage {
    /// The dominant language of the prepared text, or nil when none can be told: links,
    /// addresses and numbers are not read.
    public static func main(of text: SummaryText) -> Locale.Language? {
        main(in: text.entries.map(\.text).joined(separator: "\n\n"))
    }

    static func main(in text: String) -> Locale.Language? {
        let words = text
            .replacing(/(?i)\b(https?:\/\/|www\.)\S+/, with: " ")
            .replacing(/\S+@\S+/, with: " ")
            .filter { !$0.isNumber }
        guard words.filter(\.isLetter).count >= 3 else { return nil }
        let recognizer = NLLanguageRecognizer()
        recognizer.processString(words)
        guard let language = recognizer.dominantLanguage, language != .undetermined else { return nil }
        return Locale.Language(identifier: slovenianOrNot(language, in: words).rawValue)
    }

    /// The language's name in British English, for the decline line: "Slovenian".
    public static func englishName(of language: Locale.Language) -> String {
        let code = language.languageCode?.identifier ?? language.minimalIdentifier
        return Locale(identifier: "en_GB").localizedString(forLanguageCode: code) ?? code
    }

    // MARK: Slovenian

    /// NaturalLanguage has no Slovenian (macOS 27, checked 2026-12-04): it reads it as Croatian,
    /// so a Slovenian thread would be declined in the wrong words. When it says Croatian, Bosnian
    /// or Serbian, words common in one and absent from the other decide; Slovenian has no "ć" or "đ".
    static func slovenianOrNot(_ language: NLLanguage, in text: String) -> NLLanguage {
        guard [NLLanguage.croatian, NLLanguage("bs"), NLLanguage("sr")].contains(language) else { return language }
        let lowered = text.lowercased()
        var score = 0
        for word in lowered.split(whereSeparator: { !$0.isLetter }) {
            if slovenianWords.contains(String(word)) { score += 1 }
            if croatianWords.contains(String(word)) { score -= 1 }
        }
        score -= lowered.filter { $0 == "ć" || $0 == "đ" }.count
        return score > 0 ? NLLanguage("sl") : language
    }

    private static let slovenianWords: Set<String> = [
        "sem", "si", "smo", "ste", "so", "bo", "bom", "bomo", "boste", "ki", "tudi", "zelo", "kot", "lahko", "še",
        "in", "v", "jaz", "kaj", "kje", "kdaj", "zdaj", "danes", "jutri", "včeraj", "ker", "vendar", "oziroma", "pa", "sredo",
    ]
    private static let croatianWords: Set<String> = [
        "sam", "smo", "koji", "koja", "koje", "također", "vrlo", "kao", "može", "još", "će", "ću", "ćemo", "i", "u", "ja",
        "što", "gdje", "kada", "sada", "danas", "sutra", "jučer", "jer", "međutim", "odnosno", "srijedu",
    ]
}
