import Foundation
import NaturalLanguage

/// The requests a thread is sent in (spec section 15, "Long threads"; plan, call 7).
///
/// A request fits when the model's own count for it, plus its answer's limit, is within the
/// budget, which comes from the model at run time. A thread that fits is one request. A longer
/// one is packed, oldest first, into parts that fit; a message too long for a part is split at
/// paragraphs, then at sentences, then, as a last resort, at words.
public struct SummaryPlan: Sendable, Equatable {
    public let requests: [SummaryRequest]

    public var isWhole: Bool { requests.count == 1 && requests[0].kind == .whole }

    public static func make(
        _ entries: [SummaryText.Entry], prompt: SummaryPrompt, model: any SummaryModel, budget: Int
    ) async throws(SummaryModelError) -> SummaryPlan {
        let whole = prompt.whole(entries)
        if try await fits(whole, limit: Summariser.answerLimit, model: model, budget: budget) {
            return SummaryPlan(requests: [whole])
        }

        // While packing, parts are numbered with the widest number they could have; the real
        // numbers, given at the end, cost no more.
        func fitsAsPart(_ group: [SummaryText.Entry]) async throws(SummaryModelError) -> Bool {
            try await fits(prompt.part(group, number: 999, of: 999), limit: Summariser.noteLimit, model: model, budget: budget)
        }

        var pieces: [SummaryText.Entry] = []
        for entry in entries {
            if try await fitsAsPart([entry]) {
                pieces.append(entry)
            } else {
                let chunks = try await pack(entry.text, level: .paragraph) { chunk throws(SummaryModelError) in
                    try await fitsAsPart([entry.with(text: chunk)])
                }
                pieces += chunks.map { entry.with(text: $0) }
            }
        }

        var groups: [[SummaryText.Entry]] = []
        var current: [SummaryText.Entry] = []
        for piece in pieces {
            let fits = try await fitsAsPart(current + [piece])
            if current.isEmpty || fits {
                current.append(piece)
            } else {
                groups.append(current)
                current = [piece]
            }
        }
        if !current.isEmpty { groups.append(current) }

        return SummaryPlan(requests: groups.enumerated().map { prompt.part($0.element, number: $0.offset + 1, of: groups.count) })
    }

    static func fits(_ request: SummaryRequest, limit: Int, model: any SummaryModel, budget: Int) async throws(SummaryModelError) -> Bool {
        try await model.tokenCount(of: request) + limit <= budget
    }

    // MARK: Splitting one text

    enum Level {
        case paragraph, sentence, word

        var finer: Level? {
            switch self {
            case .paragraph: .sentence
            case .sentence: .word
            case .word: nil
            }
        }

        var joiner: String { self == .paragraph ? "\n\n" : " " }
    }

    /// `text` in as few chunks as fit, each as long as fits, in order. A unit that doesn't fit
    /// alone is split at the next finer level.
    static func pack(
        _ text: String, level: Level, fits: (String) async throws(SummaryModelError) -> Bool
    ) async throws(SummaryModelError) -> [String] {
        var chunks: [String] = []
        var current: [String] = []
        for unit in units(of: text, at: level) {
            if try await fits((current + [unit]).joined(separator: level.joiner)) {
                current.append(unit)
                continue
            }
            if !current.isEmpty {
                chunks.append(current.joined(separator: level.joiner))
                current = []
            }
            if try await fits(unit) {
                current = [unit]
            } else if let finer = level.finer {
                chunks += try await pack(unit, level: finer, fits: fits)
            } else {
                throw .failed(reason: "one word is longer than a request")
            }
        }
        if !current.isEmpty { chunks.append(current.joined(separator: level.joiner)) }
        return chunks
    }

    static func units(of text: String, at level: Level) -> [String] {
        switch level {
        case .paragraph:
            return text.components(separatedBy: "\n\n").filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
        case .sentence:
            let tokenizer = NLTokenizer(unit: .sentence)
            tokenizer.string = text
            var sentences: [String] = []
            tokenizer.enumerateTokens(in: text.startIndex..<text.endIndex) { range, _ in
                let sentence = text[range].trimmingCharacters(in: .whitespacesAndNewlines)
                if !sentence.isEmpty { sentences.append(sentence) }
                return true
            }
            return sentences
        case .word:
            return text.split(whereSeparator: { $0.isWhitespace }).map(String.init)
        }
    }
}

extension SummaryText.Entry {
    func with(text: String) -> SummaryText.Entry {
        SummaryText.Entry(messageID: messageID, sender: sender, date: date, text: text)
    }
}
