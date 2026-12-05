import Foundation
import NaturalLanguage

/// What the model is given for one thread (spec section 15, "What the model is given"): the
/// stored text of each message, oldest first, each marked with its sender and date, with quoted
/// replies and signatures removed so the same words are not counted several times.
///
/// The stored text itself is never changed: search reads exactly what it read before.
public struct SummaryText: Sendable, Equatable {
    public struct Entry: Sendable, Equatable {
        public let messageID: UUID
        /// "You" for the reader's own messages; otherwise the sender's name, or address.
        public let sender: String
        public let date: Date
        public let text: String
    }

    /// The messages with words of their own, oldest first.
    public let entries: [Entry]
    /// Every message whose stored text was read, oldest first, including one left with no words
    /// of its own (a reply that only quotes). The summary covers these.
    public let covered: [UUID]
    /// Messages whose text isn't stored yet (plan, Q3).
    public let missing: [UUID]
    /// The words in `entries`: the control shows above 200 (spec section 15).
    public let wordCount: Int

    /// At this many words or fewer a thread offers no summary (spec section 15).
    public static let wordsWithoutSummary = 200

    /// Over 200 words: the thread offers "Summarise".
    public var offersSummary: Bool { wordCount > Self.wordsWithoutSummary }

    /// - Drafts and messages that sit only in Trash or Junk are left out.
    /// - A message from `reader`, or in a Sent mailbox, is marked "You".
    public static func make(thread: [Message], bodies: [UUID: MessageBody], mailboxes: [Mailbox], reader: EmailAddress) -> SummaryText {
        let roles = Dictionary(mailboxes.map { ($0.id, $0.role) }, uniquingKeysWith: { first, _ in first })
        let included = thread
            .filter { isIncluded($0, roles: roles) }
            .sorted { ($0.date, $0.id.uuidString) < ($1.date, $1.id.uuidString) }

        var stored: [(message: Message, lines: [String])] = []
        var missing: [UUID] = []
        for message in included {
            guard let body = bodies[message.id] else {
                missing.append(message.id)
                continue
            }
            stored.append((message, SummaryQuotes.strip(body.plainText ?? "")))
        }

        let closings = SummaryQuotes.withoutRepeatedClosings(stored.map(\.lines), senders: stored.map { $0.message.from.address.lowercased() })
        let texts = SummaryQuotes.withoutRepeatedParagraphs(closings)

        let readerAddress = reader.address.lowercased()
        var entries: [Entry] = []
        for (item, text) in zip(stored, texts) where !text.isEmpty {
            let message = item.message
            let isOwn = message.from.address.lowercased() == readerAddress || message.mailboxIDs.contains { roles[$0] == .sent }
            let name = message.from.name?.trimmingCharacters(in: .whitespaces)
            let sender = isOwn ? "You" : (name?.isEmpty == false ? name! : message.from.address)
            entries.append(Entry(messageID: message.id, sender: sender, date: message.date, text: text))
        }
        return SummaryText(
            entries: entries,
            covered: stored.map(\.message.id),
            missing: missing,
            wordCount: entries.reduce(0) { $0 + words(in: $1.text) }
        )
    }

    /// The messages a summary of the thread reads, their text stored or not: what `make` covers
    /// or lists as missing. A kept summary is checked against them (final review I1, I2).
    public static func reads(_ thread: [Message], mailboxes: [Mailbox]) -> Set<UUID> {
        let roles = Dictionary(mailboxes.map { ($0.id, $0.role) }, uniquingKeysWith: { first, _ in first })
        return Set(thread.filter { isIncluded($0, roles: roles) }.map(\.id))
    }

    private static func isIncluded(_ message: Message, roles: [UUID: Mailbox.Role?]) -> Bool {
        let messageRoles = message.mailboxIDs.map { roles[$0] ?? nil }
        if messageRoles.contains(.drafts) { return false }
        let binned = !messageRoles.isEmpty && messageRoles.allSatisfy { $0 == .trash || $0 == .junk }
        return !binned
    }

    /// Words as NaturalLanguage counts them, so text without spaces between words counts too.
    static func words(in text: String) -> Int {
        let tokenizer = NLTokenizer(unit: .word)
        tokenizer.string = text
        var count = 0
        tokenizer.enumerateTokens(in: text.startIndex..<text.endIndex) { _, _ in
            count += 1
            return true
        }
        return count
    }
}

/// The rules that remove quoted replies and signatures (plan, call 4).
enum SummaryQuotes {
    // MARK: One message at a time

    /// A message's lines without its quoted replies, an earlier message under it, its `-- `
    /// signature and mobile footers. Forwarded messages are kept: they are new to the thread.
    static func strip(_ text: String) -> [String] {
        var lines = text.replacing("\r\n", with: "\n").replacing("\r", with: "\n")
            .split(separator: "\n", omittingEmptySubsequences: false)
            .map { String($0).trimmingTrailingWhitespace() }

        if let cut = firstCut(in: lines) {
            lines = Array(lines[..<cut])
        }
        // What is left of a reply with marked quotes: its own lines, without the marked ones and
        // the attribution above them.
        var kept: [String] = []
        var index = 0
        while index < lines.count {
            if let span = attribution(at: index, in: lines) {
                index += span
                continue
            }
            if !isQuoted(lines[index]), !isMobileFooter(lines[index]) { kept.append(lines[index]) }
            index += 1
        }
        return trimmed(kept)
    }

    /// Where the message's own words end: a `-- ` signature, Outlook's original-message marker or
    /// header block, or an attribution line with an unmarked quote under it.
    private static func firstCut(in lines: [String]) -> Int? {
        var index = 0
        while index < lines.count {
            let line = lines[index]
            if line == "--" { return index }
            if isOriginalMessageMarker(line) { return index }
            if isHeaderBlock(at: index, in: lines), !followsForwardMarker(index, in: lines) {
                return startOfSeparator(before: index, in: lines)
            }
            if let span = attribution(at: index, in: lines) {
                // Quote marks under it: an interleaved or ordinary reply, whose marked lines go
                // one by one. None: the quote lost its marks (HTML mail), so everything under it goes.
                let marked = lines[(index + span)...].contains(where: isQuoted)
                if !marked { return index }
            }
            index += 1
        }
        return nil
    }

    static func isQuoted(_ line: String) -> Bool {
        line.drop { $0 == " " || $0 == "\t" }.first == ">"
    }

    /// "On … wrote:" and its forms in other languages, on one line or wrapped over two. It names
    /// a date or an address, so "Here is what Luka wrote:" isn't one.
    static func attribution(at index: Int, in lines: [String]) -> Int? {
        if isAttribution(lines[index]) { return 1 }
        // Wrapped: only the end of the line ("<hana@example.test> wrote:") moved to the next.
        guard index + 1 < lines.count, !lines[index].isEmpty, !lines[index].hasSuffix(":") else { return nil }
        let next = lines[index + 1]
        guard next.count <= 60, !isAttribution(next), isAttribution(lines[index] + " " + next) else { return nil }
        return 2
    }

    private static func isAttribution(_ line: String) -> Bool {
        let text = line.trimmingCharacters(in: .whitespaces)
        guard text.hasSuffix(":"), text.count <= 300, !isQuoted(text) else { return false }
        guard text.contains(where: { $0.isNumber || $0 == "@" }) else { return false }
        return text.firstMatch(of: attributionVerb) != nil
    }

    nonisolated(unsafe) private static let attributionVerb =
        /(?i)\b(wrote|schrieb|a écrit|escribió|ha scritto|schreef|napisal|napisala|napisao|napisalo|skrev|kirjoitti)\b/

    private static func isOriginalMessageMarker(_ line: String) -> Bool {
        line.trimmingCharacters(in: .whitespaces).firstMatch(of: originalMessage) != nil
    }

    nonisolated(unsafe) private static let originalMessage =
        /(?i)^-{2,}\s*(original message|ursprüngliche nachricht|message d'origine|mensaje original|messaggio originale|oorspronkelijk bericht|izvirno sporočilo|izvorna poruka)\s*-{2,}$/

    /// Outlook's block under a reply: "From:", then "Sent:" or "Date:", and "To:" or "Subject:".
    private static func isHeaderBlock(at index: Int, in lines: [String]) -> Bool {
        guard hasField(lines[index], fromFields) else { return false }
        let next = lines[(index + 1)..<min(index + 6, lines.count)]
        return next.contains { hasField($0, dateFields) } && next.contains { hasField($0, toFields) }
    }

    private static let fromFields = ["From:", "Von:", "De :", "De:", "Da:", "Van:", "Od:", "Šalje:", "Pošiljatelj:"]
    private static let dateFields = ["Sent:", "Date:", "Gesendet:", "Datum:", "Envoyé :", "Date :", "Enviado:", "Fecha:", "Inviato:", "Data:", "Verzonden:", "Poslano:", "Poslato:"]
    private static let toFields = ["To:", "Subject:", "An:", "Betreff:", "À :", "Objet :", "Para:", "Asunto:", "A:", "Oggetto:", "Aan:", "Onderwerp:", "Za:", "Zadeva:", "Prima:", "Predmet:"]

    private static func hasField(_ line: String, _ fields: [String]) -> Bool {
        let text = line.trimmingCharacters(in: .whitespaces).replacing("*", with: "")
        return fields.contains { text.hasPrefix($0) }
    }

    /// A forwarded message keeps its header block: the line before it says it was forwarded.
    private static func followsForwardMarker(_ index: Int, in lines: [String]) -> Bool {
        guard let previous = lines[..<index].last(where: { !$0.trimmingCharacters(in: .whitespaces).isEmpty }) else { return false }
        let text = previous.lowercased()
        return ["forward", "weitergeleitet", "transféré", "réexpédié", "reenviado", "inoltrato", "doorgestuurd", "posredovan", "proslijeđen"]
            .contains { text.contains($0) }
    }

    /// A line of underscores or dashes just above a header block goes with it.
    private static func startOfSeparator(before index: Int, in lines: [String]) -> Int {
        var start = index
        while start > 0 {
            let line = lines[start - 1].trimmingCharacters(in: .whitespaces)
            if line.isEmpty || (line.count >= 5 && line.allSatisfy { $0 == "_" || $0 == "-" }) {
                start -= 1
            } else {
                break
            }
        }
        return start
    }

    private static func isMobileFooter(_ line: String) -> Bool {
        let text = line.trimmingCharacters(in: .whitespaces)
        guard text.count <= 60 else { return false }
        return ["Sent from my ", "Sent from Mail for ", "Get Outlook for ", "Von meinem ", "Envoyé de mon ", "Enviado desde mi ",
                "Inviato da ", "Verzonden vanaf mijn ", "Poslano iz ", "Poslano z ", "Poslano s ", "Poslano sa "]
            .contains { text.hasPrefix($0) }
    }

    private static func trimmed(_ lines: [String]) -> [String] {
        var lines = lines
        while let last = lines.last, last.trimmingCharacters(in: .whitespaces).isEmpty { lines.removeLast() }
        while let first = lines.first, first.trimmingCharacters(in: .whitespaces).isEmpty { lines.removeFirst() }
        // Blank lines collapse to one, so paragraphs are separated by exactly one empty line.
        var result: [String] = []
        for line in lines {
            let blank = line.trimmingCharacters(in: .whitespaces).isEmpty
            if blank, result.last?.isEmpty == true { continue }
            result.append(blank ? "" : line)
        }
        return result
    }

    // MARK: Across the thread

    /// A closing block of at least two lines that ends two or more of one sender's messages is
    /// removed from each of them: a signature without `-- ` above it.
    static func withoutRepeatedClosings(_ messages: [[String]], senders: [String]) -> [[String]] {
        var cut = Array(repeating: 0, count: messages.count)
        for first in messages.indices {
            for second in messages.indices where second > first && senders[second] == senders[first] {
                let length = commonClosing(messages[first], messages[second])
                cut[first] = max(cut[first], length)
                cut[second] = max(cut[second], length)
            }
        }
        return zip(messages, cut).map { lines, length in trimmed(Array(lines.dropLast(length))) }
    }

    /// The lines that end both messages, if they hold two to twelve lines with words and leave
    /// each message something of its own.
    private static func commonClosing(_ first: [String], _ second: [String]) -> Int {
        var length = 0
        while length < first.count, length < second.count,
              collapsed(first[first.count - 1 - length]) == collapsed(second[second.count - 1 - length]) {
            length += 1
        }
        // A blank line at its top belongs to the message above it.
        while length > 0, first[first.count - length].isEmpty { length -= 1 }
        let worded = first.suffix(length).filter { !$0.isEmpty }.count
        guard worded >= 2, worded <= 12, length < first.count, length < second.count else { return 0 }
        return length
    }

    /// Each message without the paragraphs that repeat, whitespace aside, a paragraph of an
    /// earlier message: quoting that lost its marks, as HTML-only mail's stored text does.
    ///
    /// A paragraph of fewer than four words ("Yes.", "Hi Nina,") is removed only beside one that
    /// went, so an answer that happens to repeat an earlier one stays.
    static func withoutRepeatedParagraphs(_ messages: [[String]]) -> [String] {
        var seen: Set<String> = []
        var result: [String] = []
        for lines in messages {
            let paragraphs = lines.split(separator: "", omittingEmptySubsequences: true).map { $0.joined(separator: "\n") }
            let keys = paragraphs.map(collapsed)
            var removed = keys.map { seen.contains($0) && wordsIn($0) >= 4 }
            var changed = true
            while changed {
                changed = false
                for index in keys.indices where !removed[index] && seen.contains(keys[index]) {
                    let beside = (index > 0 && removed[index - 1]) || (index + 1 < keys.count && removed[index + 1])
                    if beside {
                        removed[index] = true
                        changed = true
                    }
                }
            }
            let kept = paragraphs.indices.filter { !removed[$0] }
            result.append(kept.map { paragraphs[$0] }.joined(separator: "\n\n"))
            seen.formUnion(kept.map { keys[$0] })
        }
        return result
    }

    private static func collapsed(_ text: String) -> String {
        text.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
    }

    private static func wordsIn(_ text: String) -> Int {
        text.split(separator: " ").count
    }
}

private extension String {
    /// The line without trailing spaces and tabs: the signature line "-- " becomes "--".
    func trimmingTrailingWhitespace() -> String {
        var text = self
        while let last = text.last, last == " " || last == "\t" { text.removeLast() }
        return text
    }
}
