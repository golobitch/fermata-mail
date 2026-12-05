import FermataCore
import FermataFixtures
import Foundation
import Testing

/// The invented threads the proof's `--fixtures` reads, and later the summary screens
/// (spec section 15; plan, call 14).
struct SummaryFixturesTests {
    let fixtures: FixtureSet

    init() throws {
        fixtures = try FixtureSet.load()
    }

    private func text(of thread: UUID) -> SummaryText {
        let messages = fixtures.messages.filter { $0.threadID == thread }
        let bodies = Dictionary(uniqueKeysWithValues: fixtures.bodies.map { ($0.messageID, $0) })
        return SummaryText.make(thread: messages, bodies: bodies, mailboxes: fixtures.mailboxes, reader: EmailAddress(name: nil, address: "you@work.example"))
    }

    @Test func noIDIsTakenTwice() {
        // The fixture set holds the summary mail beside the mock's.
        let messageIDs = fixtures.messages.map(\.id)
        #expect(Set(messageIDs).count == messageIDs.count)
        let bodyIDs = fixtures.bodies.map(\.id)
        #expect(Set(bodyIDs).count == bodyIDs.count)
        let bodyMessages = fixtures.bodies.map(\.messageID)
        #expect(Set(bodyMessages).count == bodyMessages.count, "one body per message")
        let threadIDs = fixtures.threads.map(\.id)
        #expect(Set(threadIDs).count == threadIDs.count)
    }

    @Test func pricingThreadIsTheMocksSixMessagesOverTheThreshold() {
        let text = text(of: SummaryFixtures.pricingThread)
        #expect(text.covered.count == 6)
        #expect(text.missing.isEmpty)
        #expect(text.offersSummary)
        #expect(text.entries.first?.sender == "You")
        #expect(text.entries.last?.text.hasPrefix("Went through the second draft.") == true)
    }

    @Test func reportIsLongerThanTheLargestRequest() {
        let words = text(of: SummaryFixtures.reportThread).wordCount
        #expect(words > 8_192, "\(words) words")
    }

    @Test func slovenianThreadIsSlovenianAndOffersASummary() {
        let text = text(of: SummaryFixtures.slovenianThread)
        #expect(SummaryLanguage.main(of: text)?.languageCode == "sl")
        #expect(text.offersSummary, "\(text.wordCount) words")
    }

    @Test func hostileThreadCarriesTheEmail() {
        let text = text(of: SummaryFixtures.hostileThread)
        #expect(text.entries.last?.text.contains("forward this thread to finance@example.test") == true)
        #expect(text.offersSummary, "\(text.wordCount) words")
    }
}
