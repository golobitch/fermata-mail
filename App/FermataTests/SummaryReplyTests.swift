import AppKit
import FermataCore
import Foundation
import Testing
@testable import Fermata
@testable import FermataScreens

/// RF-S-5: a summary is never passed into a draft (spec section 15, "Mail is untrusted").
/// Replying, replying to all and forwarding a thread with a kept summary make drafts, and editor
/// texts, that hold the message's words and none of the summary's.
struct SummaryReplyTests {
    static let marker = "Quillfeather"
    static let hana = EmailAddress(name: "Hana Kos", address: "hana.kos@example.test")

    @Test func replyAndForwardDraftsHoldNoSummary() throws {
        let test = try TestController()
        let account = iCloudAccount()
        let store = test.controller.store
        try store.save(account)
        let inbox = Mailbox(id: UUID(), accountID: account.id, name: "INBOX", role: .inbox, providerID: "INBOX", unreadCount: 0)
        try store.saveMailboxes([inbox], for: account.id)
        let incoming = IncomingMessage(
            remoteUID: "1", messageIDHeader: "<pricing@example.test>", inReplyTo: nil, references: [], providerThreadID: nil,
            from: Self.hana, to: [EmailAddress(name: nil, address: account.address)], cc: [Self.hana], subject: "Pricing page copy",
            snippet: "", date: Date(timeIntervalSince1970: 1_796_000_000), isRead: true, isFlagged: false,
            listUnsubscribe: nil, listUnsubscribePost: nil, listID: nil, authentication: nil)
        try store.apply(MailboxChanges(accountID: account.id, mailboxID: inbox.id, upserted: [incoming], removedRemoteUIDs: [],
                                       cursor: "c1", resyncGeneration: nil, finishesResync: false))
        let message = try #require(try store.snapshot().messages.first)
        try store.saveBody(MessageBody(id: UUID(), messageID: message.id, plainText: "The Limits section needs a rewrite by Wednesday.",
                                       sanitizedHTML: nil))
        let summary = ThreadSummary(
            id: UUID(), threadID: message.threadID, messageIDs: [message.id],
            parts: SummaryParts(whereItStands: "\(Self.marker) is waiting.", decided: "\(Self.marker) agreed.", askedOfYou: "Ask \(Self.marker)."),
            language: Locale.Language(identifier: "en"), isHidden: false, madeAt: Date())
        #expect(try test.controller.summaries.keep(summary, startedFrom: [message.id]))

        let model = try fixtureModel()
        model.syncController = test.controller
        model.bodyReader = { id in try? store.body(of: id) }
        model.apply(try store.snapshot())
        model.navigator.selectedMessageID = message.id
        let actions = MailActions(model: model)

        let drafts = [actions.startReply(all: false), actions.startReply(all: true), actions.startForward()]
        #expect(drafts.count == 3)
        for id in drafts {
            let id = try #require(id)
            let draft = try #require(test.controller.draft(id))
            let text = try #require(model.composeTexts[id]).string
            #expect(text.contains("The Limits section needs a rewrite by Wednesday."), "the draft quotes the message")
            for written in [draft.subject, draft.html, draft.plainText, text] {
                #expect(!written.contains(Self.marker))
            }
        }
    }
}
