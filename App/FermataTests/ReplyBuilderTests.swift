import FermataCore
import Foundation
import Testing
@testable import Fermata

/// Task 2.5b: replies and forwards start from the message they answer.
struct ReplyBuilderTests {
    static let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Ljubljana")!
        calendar.locale = Locale(identifier: "en_GB")
        return calendar
    }()
    static let me = EmailAddress(name: "Tadej", address: "tadej@icloud.test")
    static let ana = EmailAddress(name: "Ana Novak", address: "ana@example.test")
    static let luka = EmailAddress(name: "Luka", address: "luka@example.test")
    static let hana = EmailAddress(name: "Hana", address: "hana@example.test")
    static let date = calendar.date(from: DateComponents(year: 2026, month: 12, day: 3, hour: 9, minute: 42))!

    static func message(from: EmailAddress = ana, to: [EmailAddress] = [me, luka], cc: [EmailAddress] = [hana],
                        subject: String = "Q1 roadmap review") -> Message {
        Message(id: UUID(), accountID: UUID(), threadID: UUID(), mailboxIDs: [], providerID: "1",
                messageIDHeader: "<m1@example.test>", from: from, to: to, cc: cc, subject: subject, snippet: "",
                date: date, isRead: true, isFlagged: false)
    }

    static let body = MessageBody(id: UUID(), messageID: UUID(), plainText: "Hi all,\nPlease review.", sanitizedHTML: nil)

    func reply(_ message: Message, all: Bool) -> Draft {
        ReplyBuilder.reply(to: message, body: Self.body, references: ["<root@example.test>"], all: all,
                           from: Self.me.address, ownAddresses: [Self.me.address], calendar: Self.calendar).draft
    }

    @Test func replyAddressesTheSender() {
        let message = Self.message()
        let draft = reply(message, all: false)
        #expect(draft.to == [Self.ana])
        #expect(draft.cc.isEmpty)
        #expect(draft.accountID == message.accountID)
        #expect(draft.messageIDHeader.hasSuffix("@icloud.test>"))
    }

    @Test func replyAllLeavesOutYourOwnAddressesAndRepeats() {
        let draft = reply(Self.message(cc: [Self.hana, Self.luka, Self.me]), all: true)
        #expect(draft.to == [Self.ana, Self.luka])
        #expect(draft.cc == [Self.hana])
    }

    @Test func replyToYourOwnMessageGoesToItsRecipients() {
        #expect(reply(Self.message(from: Self.me, to: [Self.luka], cc: []), all: false).to == [Self.luka])
    }

    @Test func subjectPrefixIsNotDoubled() {
        #expect(reply(Self.message(), all: false).subject == "Re: Q1 roadmap review")
        #expect(reply(Self.message(subject: "RE: Q1 roadmap review"), all: false).subject == "RE: Q1 roadmap review")
        let forward = { (subject: String) in
            ReplyBuilder.forward(Self.message(subject: subject), body: Self.body, from: Self.me.address, calendar: Self.calendar).draft.subject
        }
        #expect(forward("Q1 roadmap review") == "Fwd: Q1 roadmap review")
        #expect(forward("Fw: Q1 roadmap review") == "Fw: Q1 roadmap review")
    }

    @Test func replyCarriesInReplyToAndReferences() {
        let draft = reply(Self.message(), all: false)
        #expect(draft.inReplyTo == "<m1@example.test>")
        #expect(draft.references == ["<root@example.test>", "<m1@example.test>"])
    }

    @Test func quoteHeaderUsesTheMessageDate() {
        let draft = reply(Self.message(), all: false)
        #expect(draft.plainText.contains("> On Thu 3 Dec 2026, at 09:42, Ana Novak wrote:"))
        #expect(draft.plainText.contains("> Hi all,\n> Please review."))
        #expect(draft.html.contains("<blockquote>"))
    }

    @Test func forwardQuotesTheOriginal() {
        let draft = ReplyBuilder.forward(Self.message(), body: Self.body, from: Self.me.address, calendar: Self.calendar).draft
        #expect(draft.to.isEmpty && draft.inReplyTo == nil)
        for line in ["---------- Forwarded message ----------", "From: Ana Novak <ana@example.test>",
                     "Date: Thu 3 Dec 2026, at 09:42", "Subject: Q1 roadmap review", "Hi all,"] {
            #expect(draft.plainText.contains(line), "\(line)")
        }
    }

    // MARK: Reply-To (final review I7)

    static let team = EmailAddress(name: "Team", address: "team@example.test")

    @Test func replyGoesToReplyTo() {
        var message = Self.message(from: EmailAddress(name: "No reply", address: "noreply@example.test"))
        message.replyTo = [Self.team]
        #expect(reply(message, all: false).to == [Self.team])
    }

    @Test func replyAllIncludesReplyTo() {
        var message = Self.message()
        message.replyTo = [Self.team]
        let draft = reply(message, all: true)
        #expect(draft.to == [Self.team, Self.luka])
        #expect(draft.cc == [Self.hana])
    }
}
