import FermataCore
import Foundation

/// Recipients suggested from past mail (task 2.5c): everyone you wrote to or heard from, across
/// every account, matched on the start of a name word or of the address, ignoring case and
/// diacritics. People you wrote to come first, then by how recently you saw them. Your own
/// addresses are never suggested.
public struct RecipientSuggestions {
    static let limit = 6

    private struct Person {
        var address: EmailAddress
        var wroteTo = 0
        var lastSeen: Date
        var words: [String]
    }

    private let people: [Person]

    /// Built once per change to the mail on screen, not on every keystroke.
    private static var cache: (revision: Int, suggestions: RecipientSuggestions)?

    public static func current(_ model: AppModel) -> RecipientSuggestions {
        if let cache, cache.revision == model.listRevision { return cache.suggestions }
        let built = RecipientSuggestions(model: model)
        cache = (model.listRevision, built)
        return built
    }

    init(model: AppModel) {
        let own = Set(model.accounts.map { $0.address.lowercased() })
        let sent = model.mailboxIDs(role: .sent)
        var byAddress: [String: Person] = [:]
        func note(_ address: EmailAddress, date: Date, wrote: Bool) {
            let key = address.address.lowercased()
            guard !own.contains(key), key.contains("@") else { return }
            var person = byAddress[key] ?? Person(address: address, lastSeen: date, words: [])
            if person.address.name == nil, address.name != nil { person.address = address }
            if wrote { person.wroteTo += 1 }
            person.lastSeen = max(person.lastSeen, date)
            byAddress[key] = person
        }
        for message in model.messages {
            if sent.isDisjoint(with: message.mailboxIDs) {
                note(message.from, date: message.date, wrote: false)
            } else {
                for address in message.to + message.cc { note(address, date: message.date, wrote: true) }
            }
        }
        people = byAddress.values.map { person in
            var person = person
            let name = (person.address.name ?? "").split { $0 == " " || $0 == "-" || $0 == "." }.map { Self.folded(String($0)) }
            person.words = name + [Self.folded(person.address.address)]
            return person
        }
    }

    public func suggestions(for text: String) -> [EmailAddress] {
        let query = Self.folded(text.trimmingCharacters(in: .whitespaces))
        guard !query.isEmpty else { return [] }
        return people
            .filter { person in person.words.contains { $0.hasPrefix(query) } }
            .sorted { ($0.wroteTo, $0.lastSeen) > ($1.wroteTo, $1.lastSeen) }
            .prefix(Self.limit)
            .map(\.address)
    }

    private static func folded(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "en_GB"))
    }
}

/// An address typed by hand: "Ana Novak <ana@example.test>", "\"Novak, Ana\" <…>" or a bare address.
public enum RecipientParser {
    public static func parse(_ text: String) -> EmailAddress? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        var name: String?
        var address = trimmed
        if let open = trimmed.lastIndex(of: "<"), trimmed.hasSuffix(">") {
            address = String(trimmed[trimmed.index(after: open)..<trimmed.index(before: trimmed.endIndex)])
            let display = trimmed[..<open].trimmingCharacters(in: .whitespaces).trimmingCharacters(in: CharacterSet(charactersIn: "\""))
            name = display.isEmpty ? nil : display
        }
        let parts = address.split(separator: "@", omittingEmptySubsequences: false)
        guard parts.count == 2, !parts[0].isEmpty, parts[1].contains("."), !parts[1].hasSuffix("."),
            !address.contains(where: { $0.isWhitespace })
        else { return nil }
        return EmailAddress(name: name, address: address)
    }
}
