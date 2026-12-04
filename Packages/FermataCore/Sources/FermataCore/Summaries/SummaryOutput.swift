import Foundation
import NaturalLanguage

/// The model's answer as the card shows it (spec section 15, "Mail is untrusted"): plain text,
/// at most two sentences and `characterCap` characters a part. Formatting marks are removed,
/// never interpreted; nothing in a part becomes a link.
public enum SummaryOutput {
    /// Owner, 2026-12-04 (plan, Q8; spec section 15, "Exact values").
    public static let characterCap = 300
    public static let sentenceCap = 2

    /// The three parts, cleaned; a part left empty is left out, and nil means none is left.
    public static func clean(_ parts: SummaryParts, language: Locale.Language?) -> SummaryParts? {
        let cleaned = SummaryParts(
            whereItStands: part(parts.whereItStands, language: language),
            decided: part(parts.decided, language: language),
            askedOfYou: part(parts.askedOfYou, language: language)
        )
        return cleaned == SummaryParts() ? nil : cleaned
    }

    static func part(_ text: String?, language: Locale.Language?) -> String? {
        guard let text else { return nil }
        let plain = withoutMarks(collapsed(withoutHiddenCharacters(text)))
        guard plain.contains(where: { $0.isLetter || $0.isNumber }) else { return nil }
        return fitted(sentences(plain, language: language))
    }

    /// Control characters, bidirectional overrides and isolates, and zero-width characters.
    static func withoutHiddenCharacters(_ text: String) -> String {
        var scalars = String.UnicodeScalarView()
        for scalar in text.unicodeScalars {
            switch scalar.value {
            case 0x0A, 0x09, 0x0D: scalars.append(" ")
            case 0x00...0x1F, 0x7F...0x9F: continue
            case 0x200B...0x200F, 0x202A...0x202E, 0x2060...0x2069, 0xFEFF: continue
            default: scalars.append(scalar)
            }
        }
        return String(scalars)
    }

    private static func collapsed(_ text: String) -> String {
        text.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
    }

    /// Markdown's marks: a leading list or heading mark, bold and italic underscores and
    /// asterisks, and backticks. A link stays as the literal text it is.
    private static func withoutMarks(_ text: String) -> String {
        var text = text.replacing("**", with: "").replacing("__", with: "").replacing("`", with: "")
        while let first = text.first, first == "-" || first == "*" || first == "#" || first == " " {
            text.removeFirst()
        }
        return collapsed(text)
    }

    /// The first `sentenceCap` sentences.
    private static func sentences(_ text: String, language: Locale.Language?) -> [String] {
        let tokenizer = NLTokenizer(unit: .sentence)
        tokenizer.string = text
        if let code = language?.languageCode?.identifier {
            tokenizer.setLanguage(NLLanguage(code))
        }
        var sentences: [String] = []
        tokenizer.enumerateTokens(in: text.startIndex..<text.endIndex) { range, _ in
            let sentence = text[range].trimmingCharacters(in: .whitespaces)
            if !sentence.isEmpty { sentences.append(sentence) }
            return sentences.count < sentenceCap
        }
        return sentences.isEmpty ? [text] : sentences
    }

    /// As many whole sentences as fit in the cap; a first sentence longer than the cap is cut.
    private static func fitted(_ sentences: [String]) -> String {
        var kept = sentences[0]
        for sentence in sentences.dropFirst() {
            let longer = kept + " " + sentence
            guard longer.count <= characterCap else { break }
            kept = longer
        }
        return capped(kept)
    }

    /// Cut at a word, with "…", when longer than the cap.
    private static func capped(_ text: String) -> String {
        guard text.count > characterCap else { return text }
        let room = text.prefix(characterCap - 1)
        let cut = room.lastIndex(of: " ").map { room[..<$0] } ?? room
        return cut.trimmingCharacters(in: .whitespaces.union(.punctuationCharacters)) + "…"
    }
}
