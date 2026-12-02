import FermataCore
import Foundation
import Testing
@testable import FermataScreens

/// Task 2.5c: recipients suggested from past mail, and addresses typed by hand.
struct RecipientSuggestionsTests {
    static let ana = EmailAddress(name: "Ana Novak", address: "ana@example.test")
    static let luka = EmailAddress(name: "Luka Horvat", address: "luka@example.test")
    static let lucija = EmailAddress(name: "Lucija Kos", address: "lucija@example.test")
    static let nina = EmailAddress(name: "Nina Kovačič", address: "kovacic@example.test")

    /// The fixture model with these messages only: each heard from `from`, or sent to `to`.
    static func model(_ mail: [(from: EmailAddress?, to: EmailAddress?, daysAgo: Double)]) throws -> AppModel {
        let model = try fixtureModel()
        let account = try #require(model.accounts.first)
        let inbox = try #require(model.mailboxes.first { $0.accountID == account.id && $0.role == .inbox })
        let sent = try #require(model.mailboxes.first { $0.accountID == account.id && $0.role == .sent })
        model.messages = mail.map { entry in
            Message(id: UUID(), accountID: account.id, threadID: UUID(), mailboxIDs: [entry.to == nil ? inbox.id : sent.id],
                    providerID: "1", messageIDHeader: "<\(UUID())@example.test>",
                    from: entry.from ?? EmailAddress(name: nil, address: account.address), to: entry.to.map { [$0] } ?? [],
                    cc: [], subject: "Hi", snippet: "", date: model.now.addingTimeInterval(-entry.daysAgo * 86_400),
                    isRead: true, isFlagged: false)
        }
        return model
    }

    @Test func matchesNameWordsAndAddressStart() throws {
        let suggestions = RecipientSuggestions(model: try Self.model([(Self.ana, nil, 1)]))
        #expect(suggestions.suggestions(for: "nov") == [Self.ana])
        #expect(suggestions.suggestions(for: "ana@") == [Self.ana])
        #expect(suggestions.suggestions(for: "xyz").isEmpty)
        #expect(suggestions.suggestions(for: "").isEmpty)
    }

    @Test func peopleYouWroteToComeFirst() throws {
        let suggestions = RecipientSuggestions(model: try Self.model([(Self.luka, nil, 1), (nil, Self.lucija, 300)]))
        #expect(suggestions.suggestions(for: "lu") == [Self.lucija, Self.luka])
    }

    @Test func diacriticsAreIgnored() throws {
        let suggestions = RecipientSuggestions(model: try Self.model([(Self.nina, nil, 1)]))
        #expect(suggestions.suggestions(for: "kovacic") == [Self.nina])
        #expect(suggestions.suggestions(for: "Kovačič") == [Self.nina])
    }

    @Test func yourOwnAddressesAreLeftOut() throws {
        let model = try Self.model([(nil, Self.ana, 1)])
        let own = try #require(model.accounts.first).address
        #expect(!RecipientSuggestions(model: model).suggestions(for: String(own.prefix(3))).contains { $0.address == own })
    }

    @Test func atMostSix() throws {
        let people = (1...9).map { EmailAddress(name: "Marko \($0)", address: "marko\($0)@example.test") }
        let suggestions = RecipientSuggestions(model: try Self.model(people.map { ($0, nil, 1) }))
        #expect(suggestions.suggestions(for: "marko").count == 6)
    }

    @Test func typedAddressesAreParsed() {
        #expect(RecipientParser.parse("Ana Novak <ana@example.test>") == Self.ana)
        #expect(RecipientParser.parse(" ana@example.test ") == EmailAddress(name: nil, address: "ana@example.test"))
        #expect(RecipientParser.parse("\"Novak, Ana\" <ana@example.test>") == EmailAddress(name: "Novak, Ana", address: "ana@example.test"))
        #expect(RecipientParser.parse("ana") == nil)
        #expect(RecipientParser.parse("ana@") == nil)
        #expect(RecipientParser.parse("ana@example") == nil)
    }
}
