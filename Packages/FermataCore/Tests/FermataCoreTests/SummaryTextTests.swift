import FermataCore
import Foundation
import Testing

/// What the model is given (spec section 15): each message's stored text, oldest first, with
/// quoted replies and signatures removed so the same words are not counted several times
/// (plan RF-S-2). All mail here is invented.
struct SummaryTextTests {
    typealias Mail = SummaryTestMail

    /// The first message, and a reply to it written as `replyText`.
    private func thread(replyText: String) -> SummaryText {
        Mail.prepare([
            Mail.mail(Mail.hana, "2026-11-27T14:02:00+01:00", Mail.firstMessage),
            Mail.mail(Mail.reader, "2026-11-27T16:40:00+01:00", in: [Mail.sent], replyText),
        ])
    }

    private func expectEachSentenceOnce(_ text: SummaryText, sourceLocation: SourceLocation = #_sourceLocation) {
        for sentence in Mail.draftSentences + [Mail.reply] {
            #expect(Mail.occurrences(of: sentence, in: text) == 1, "\(sentence)", sourceLocation: sourceLocation)
        }
    }

    // MARK: Quoted replies (RF-S-2)

    @Test func gmailReplyKeepsEachSentenceOnce() {
        let text = thread(replyText: """
            \(Mail.reply)

            On Fri, 27 Nov 2026 at 14:02, Hana Kos <hana@example.test>
            wrote:
            \(Mail.quotedFirstMessage)
            """)
        #expect(text.entries[1].text == Mail.reply)
        expectEachSentenceOnce(text)
    }

    @Test func appleMailReply() {
        let text = thread(replyText: """
            \(Mail.reply)

            > On 27 Nov 2026, at 14:02, Hana Kos <hana@example.test> wrote:
            >
            \(Mail.quotedFirstMessage)
            """)
        #expect(text.entries[1].text == Mail.reply)
        expectEachSentenceOnce(text)
    }

    @Test func outlookReplyCutsAtOriginalMessageBlock() {
        let text = thread(replyText: """
            \(Mail.reply)

            ________________________________
            From: Hana Kos <hana@example.test>
            Sent: Friday, 27 November 2026 14:02
            To: Nina Kralj <nina@example.test>
            Subject: Pricing page copy

            \(Mail.firstMessage)
            """)
        #expect(text.entries[1].text == Mail.reply)
        expectEachSentenceOnce(text)
    }

    @Test func outlookOriginalMessageMarker() {
        let text = thread(replyText: """
            \(Mail.reply)

            -----Original Message-----
            From: Hana Kos <hana@example.test>
            Sent: Friday, 27 November 2026 14:02

            \(Mail.firstMessage)
            """)
        #expect(text.entries[1].text == Mail.reply)
    }

    /// HTML-only mail: its stored text has lost the quote marks and here the attribution line too,
    /// because a blockquote becomes plain paragraphs.
    @Test func htmlOnlyReplyDropsRepeatedParagraphs() {
        let text = thread(replyText: """
            \(Mail.reply)

            \(Mail.firstMessage)
            """)
        #expect(text.entries[1].text == Mail.reply)
        expectEachSentenceOnce(text)
    }

    @Test func shortParagraphRepeatedOnItsOwnIsKept() {
        let text = Mail.prepare([
            Mail.mail(Mail.hana, "2026-11-27T14:02:00+01:00", "Is Thursday still the plan for the launch?\n\nYes."),
            Mail.mail(Mail.luka, "2026-11-27T15:00:00+01:00", "Should the Add-ons section mention the January prices?\n\nYes."),
        ])
        #expect(text.entries[1].text.hasSuffix("Yes."))
    }

    @Test func slovenianAttributionLine() {
        let text = thread(replyText: """
            Hvala, Hana. Oba razdelka pošljem v sredo zjutraj.

            27. nov. 2026 ob 14:02 je Hana Kos <hana@example.test> napisal(a):
            \(Mail.quotedFirstMessage)
            """)
        #expect(text.entries[1].text == "Hvala, Hana. Oba razdelka pošljem v sredo zjutraj.")
    }

    @Test func germanAttributionLine() {
        let text = thread(replyText: """
            Danke, Hana. Ich schicke beide Abschnitte am Mittwoch.

            Am 27.11.2026 um 14:02 schrieb Hana Kos <hana@example.test>:
            \(Mail.quotedFirstMessage)
            """)
        #expect(text.entries[1].text == "Danke, Hana. Ich schicke beide Abschnitte am Mittwoch.")
    }

    @Test func interleavedAnswersAreKept() {
        let text = thread(replyText: """
            On Fri, 27 Nov 2026 at 14:02, Hana Kos <hana@example.test> wrote:
            > Can you rewrite those two by Wednesday?

            Yes, both by Wednesday noon.

            > Then we publish on Thursday.

            Thursday is fine.
            """)
        #expect(text.entries[1].text == "Yes, both by Wednesday noon.\n\nThursday is fine.")
    }

    @Test func sentenceThatMentionsWritingIsNotAnAttribution() {
        let text = Mail.prepare([
            Mail.mail(Mail.hana, "2026-11-27T14:02:00+01:00", "Here is what Luka wrote:\n\nThe add-on prices go up in January."),
        ])
        #expect(text.entries[0].text == "Here is what Luka wrote:\n\nThe add-on prices go up in January.")
    }

    // MARK: Signatures

    @Test func dashDashSignatureRemoved() {
        let text = Mail.prepare([
            Mail.mail(Mail.hana, "2026-11-27T14:02:00+01:00", "Thursday works.\n\n-- \nHana Kos\nProduct lead, Kestrel\n+386 1 555 0100"),
        ])
        #expect(text.entries[0].text == "Thursday works.")
    }

    @Test func mobileFooterRemoved() {
        let text = Mail.prepare([
            Mail.mail(Mail.hana, "2026-11-27T14:02:00+01:00", "Thursday works for me.\n\nSent from my iPhone"),
            Mail.mail(Mail.luka, "2026-11-27T15:02:00+01:00", "Wednesday is better.\n\nGet Outlook for iOS"),
        ])
        #expect(text.entries.map(\.text) == ["Thursday works for me.", "Wednesday is better."])
    }

    @Test func repeatedClosingBlockRemoved() {
        let closing = "Best,\nHana Kos\nProduct lead, Kestrel"
        let text = Mail.prepare([
            Mail.mail(Mail.hana, "2026-11-27T14:02:00+01:00", "The Limits section needs a rewrite.\n\n\(closing)"),
            Mail.mail(Mail.luka, "2026-11-27T15:00:00+01:00", "I can look at Limits tomorrow."),
            Mail.mail(Mail.hana, "2026-11-28T09:10:00+01:00", "Thanks, tomorrow is fine.\n\n\(closing)"),
        ])
        #expect(text.entries.map(\.text) == ["The Limits section needs a rewrite.", "I can look at Limits tomorrow.", "Thanks, tomorrow is fine."])
    }

    @Test func oneOffClosingKept() {
        let text = Mail.prepare([
            Mail.mail(Mail.hana, "2026-11-27T14:02:00+01:00", "The Limits section needs a rewrite.\n\nBest,\nHana Kos\nProduct lead, Kestrel"),
            Mail.mail(Mail.hana, "2026-11-28T09:10:00+01:00", "Thanks, tomorrow is fine.\n\nCheers,\nHana"),
        ])
        #expect(text.entries[0].text.hasSuffix("Product lead, Kestrel"))
        #expect(text.entries[1].text.hasSuffix("Cheers,\nHana"))
    }

    @Test func forwardedMessageKept() {
        let text = Mail.prepare([
            Mail.mail(Mail.hana, "2026-11-27T14:02:00+01:00", """
                Forwarding Luka's note for context.

                ---------- Forwarded message ---------
                From: Luka Zupan <luka@example.test>
                Date: Thu, 26 Nov 2026 at 10:15
                Subject: Add-on prices
                To: Hana Kos <hana@example.test>

                The add-on prices go up by ten percent in January.
                """),
        ])
        #expect(text.entries[0].text.contains("The add-on prices go up by ten percent in January."))
        #expect(text.entries[0].text.contains("From: Luka Zupan"))
    }

    // MARK: Which messages, and how they are marked

    @Test func draftsAndTrashOnlyLeftOut() {
        let kept = Mail.mail(Mail.hana, "2026-11-27T14:02:00+01:00", "The Limits section needs a rewrite.")
        let inTrashAndInbox = Mail.mail(Mail.luka, "2026-11-27T15:00:00+01:00", in: [Mail.inbox, Mail.trash], "I can look at Limits tomorrow.")
        let text = Mail.prepare([
            kept,
            Mail.mail(Mail.reader, "2026-11-27T16:00:00+01:00", in: [Mail.drafts], "Draft reply, not sent."),
            Mail.mail(Mail.luka, "2026-11-27T17:00:00+01:00", in: [Mail.trash], "Deleted message."),
            Mail.mail(Mail.luka, "2026-11-27T18:00:00+01:00", in: [Mail.junk], "Junk message."),
            inTrashAndInbox,
        ])
        #expect(text.entries.map(\.messageID) == [kept.message.id, inTrashAndInbox.message.id])
        #expect(text.covered == [kept.message.id, inTrashAndInbox.message.id])
    }

    /// What a kept summary is checked against (final review I1, I2): the messages a summary
    /// reads, with their text stored or not, whatever else sits in the thread.
    @Test func readsTheMessagesTheTextIncludes() {
        let mails = [
            Mail.mail(Mail.hana, "2026-11-27T14:02:00+01:00", "The Limits section needs a rewrite."),
            Mail.mail(Mail.luka, "2026-11-27T15:00:00+01:00", nil),
            Mail.mail(Mail.reader, "2026-11-27T16:00:00+01:00", in: [Mail.drafts], "Draft reply, not sent."),
            Mail.mail(Mail.luka, "2026-11-27T17:00:00+01:00", in: [Mail.trash], "Deleted message."),
        ]
        let text = Mail.prepare(mails)
        let reads = SummaryText.reads(mails.map(\.message), mailboxes: Mail.mailboxes)
        #expect(reads == Set(text.covered + text.missing))
        #expect(reads == [mails[0].message.id, mails[1].message.id])
    }

    @Test func ownMessagesMarkedYou() {
        let fromAlias = EmailAddress(name: "Nina", address: "nina.kralj@example.test")
        let text = Mail.prepare([
            Mail.mail(EmailAddress(name: "N. Kralj", address: "NINA@example.test"), "2026-11-27T14:02:00+01:00", "The Limits section needs a rewrite."),
            Mail.mail(fromAlias, "2026-11-27T15:00:00+01:00", in: [Mail.sent], "Sent from another address of mine."),
            Mail.mail(Mail.hana, "2026-11-27T16:00:00+01:00", "Thanks."),
            Mail.mail(EmailAddress(name: nil, address: "ops@example.test"), "2026-11-27T17:00:00+01:00", "An automatic notice."),
        ])
        #expect(text.entries.map(\.sender) == ["You", "You", "Hana Kos", "ops@example.test"])
    }

    @Test func oldestFirst() {
        let text = Mail.prepare([
            Mail.mail(Mail.luka, "2026-11-28T09:00:00+01:00", "Third."),
            Mail.mail(Mail.hana, "2026-11-27T09:00:00+01:00", "First."),
            Mail.mail(Mail.reader, "2026-11-27T19:00:00+01:00", in: [Mail.sent], "Second."),
        ])
        #expect(text.entries.map(\.text) == ["First.", "Second.", "Third."])
    }

    @Test func wordCountExcludesQuotes() {
        let own = Array(repeating: "rewrite", count: 180).joined(separator: " ")
        let quoted = (0..<40).map { _ in "> " + Array(repeating: "pricing", count: 10).joined(separator: " ") }.joined(separator: "\n")
        let text = Mail.prepare([
            Mail.mail(Mail.hana, "2026-11-27T14:02:00+01:00", "\(own)\n\nOn Thu, 26 Nov 2026 at 10:15, Luka Zupan <luka@example.test> wrote:\n\(quoted)"),
        ])
        #expect(text.wordCount == 180)
    }

    @Test func wordCountHandlesTextWithoutSpaces() {
        let text = Mail.prepare([Mail.mail(Mail.hana, "2026-11-27T14:02:00+01:00", "価格ページの第二稿を読みました。")])
        #expect(text.wordCount > 3)
    }

    @Test func missingBodiesListed() {
        let stored = Mail.mail(Mail.hana, "2026-11-27T14:02:00+01:00", "The Limits section needs a rewrite.")
        let notYet = Mail.mail(Mail.luka, "2026-11-27T15:00:00+01:00", nil)
        let text = Mail.prepare([stored, notYet])
        #expect(text.entries.map(\.messageID) == [stored.message.id])
        #expect(text.missing == [notYet.message.id])
        #expect(text.covered == [stored.message.id])
    }

    @Test func messageWithOnlyQuotedTextIsCoveredButHasNoEntry() {
        let first = Mail.mail(Mail.hana, "2026-11-27T14:02:00+01:00", Mail.firstMessage)
        let onlyQuote = Mail.mail(Mail.luka, "2026-11-27T15:00:00+01:00", "On Fri, 27 Nov 2026 at 14:02, Hana Kos <hana@example.test> wrote:\n\(Mail.quotedFirstMessage)")
        let text = Mail.prepare([first, onlyQuote])
        #expect(text.entries.map(\.messageID) == [first.message.id])
        #expect(text.covered == [first.message.id, onlyQuote.message.id])
    }

    @Test func offersASummaryOverTwoHundredWords() {
        func text(words: Int) -> SummaryText {
            Mail.prepare([Mail.mail(Mail.hana, "2026-11-27T14:02:00+01:00", String(repeating: "copy ", count: words))])
        }
        #expect(text(words: 200).wordCount == 200)
        #expect(!text(words: 200).offersSummary)
        #expect(text(words: 201).offersSummary)
    }
}
