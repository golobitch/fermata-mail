import AppKit
import FermataCore
import Foundation
import Testing
@testable import Fermata
@testable import FermataScreens

/// Task 2.5b: in store mode Compose edits a real draft: saved as you type, saved to the server
/// on close, sent after the send delay.
struct ComposeDraftTests {
    struct Setup {
        let test: TestController
        let model: AppModel
        let compose: ComposeModel
        let account: Account
        var store: MailStore { test.controller.store }
        var draftID: Draft.ID { compose.draftID! }

        func queued() throws -> [OutboxAction] { try store.outbox(account: account.id) }

        /// The send desk lists the store's sends as they are at `now`, as each snapshot does.
        func showSends(at now: Date) throws {
            let store = store
            model.sendDesk.show(WaitingSend.list(try store.snapshot(), at: now) { try? store.draft($0) })
        }
    }

    static let ana = EmailAddress(name: "Ana Novak", address: "ana@example.test")

    static func setUp(draftFiles: URL? = nil) throws -> Setup {
        let test = try TestController()
        let account = iCloudAccount()
        try test.controller.store.save(account)
        let model = try fixtureModel()
        model.syncController = test.controller
        model.draftFilesFolder = draftFiles ?? FileManager.default.temporaryDirectory.appending(path: "fermata-drafts-\(UUID())", directoryHint: .isDirectory)
        model.apply(try test.controller.store.snapshot())
        let compose = ComposeModel(start: ReplyBuilder.new(account: account), model: model, saveDelay: .milliseconds(50))
        return Setup(test: test, model: model, compose: compose, account: account)
    }

    @Test func typingSavesTheDraftAfterADelay() async throws {
        let setup = try Self.setUp()
        setup.compose.textChanged(NSAttributedString(string: "Hello there"))

        let store = setup.store, id = setup.draftID
        #expect(await eventually { (try? store.draft(id))?.plainText == "Hello there" })
    }

    @Test func closingQueuesOneSaveDraft() throws {
        let setup = try Self.setUp()
        setup.compose.subject = "Plans"

        setup.compose.close()
        setup.compose.close()

        #expect(try setup.queued().map(\.kind) == [.saveDraft(draftID: setup.draftID)])
        #expect(try setup.store.draft(setup.draftID)?.subject == "Plans")
    }

    @Test func sendQueuesASendTenSecondsOut() throws {
        let setup = try Self.setUp()
        setup.compose.to = [Self.ana]

        setup.compose.send()
        setup.compose.close()

        let queued = try setup.queued()
        #expect(queued.map(\.kind) == [.send(draftID: setup.draftID)], "closing after Send saves nothing more")
        let due = try #require(queued.first?.notBefore)
        #expect(abs(due.timeIntervalSinceNow - 10) < 2)
        try setup.showSends(at: try #require(queued.first).createdAt)
        #expect(setup.model.sendDesk.sends.map(\.draftID) == [setup.draftID])
    }

    /// Send delay: Undo puts the draft back in Drafts and opens no window (plan call 3).
    @Test func undoPutsTheDraftBackInDrafts() throws {
        let setup = try Self.setUp()
        setup.compose.to = [Self.ana]
        setup.compose.send()
        let send = try #require(try setup.queued().first)
        try setup.showSends(at: send.createdAt)

        #expect(setup.model.sendDesk.undo(send.id) == .backInDrafts)
        #expect(try setup.queued().map(\.kind) == [.saveDraft(draftID: setup.draftID)])
        #expect(try setup.store.draft(setup.draftID) != nil)
        #expect(setup.model.sendDesk.line == "Back in Drafts. Nothing was sent.")
    }

    @Test func failedSendShowsInTheNotice() throws {
        let setup = try Self.setUp()
        setup.compose.subject = "Hello"
        setup.compose.to = [Self.ana]
        setup.compose.send()
        let send = try #require(try setup.queued().first)
        try setup.store.markFailed(send.id, reason: "The server refused the change.")
        setup.model.apply(try setup.store.snapshot())

        #expect(OutboxNotice.text(for: setup.model) == "Couldn't send “Hello”: The server refused the change.")
    }

    @Test func discardRemovesTheDraftEverywhere() throws {
        let setup = try Self.setUp()
        setup.compose.textChanged(NSAttributedString(string: "Never mind"))
        let header = try #require(setup.compose.messageIDHeader)

        setup.compose.discard()

        #expect(try setup.store.draft(setup.draftID) == nil)
        #expect(try setup.queued().map(\.kind) == [.deleteDraft(messageIDHeader: header)])
    }

    /// A restored window whose draft is gone (sent, say) opens a new draft, never fixture data.
    @Test func storeModeNeverShowsTheFixtureDraft() throws {
        let setup = try Self.setUp()
        for missing in [UUID(), nil] {
            let compose = ComposeModel.open(draftID: missing, model: setup.model)
            #expect(compose.isStoreDraft)
            #expect(compose.subject.isEmpty && compose.to.isEmpty)
        }
    }

    /// Final review I3: a send that keeps failing is never silent; it isn't failed for good either.
    @Test func stalledSendShowsInTheNotice() throws {
        let setup = try Self.setUp()
        setup.compose.subject = "Hello"
        setup.compose.to = [Self.ana]
        setup.compose.send()
        let send = try #require(try setup.queued().first)
        for _ in 0..<3 { try setup.store.retryLater(send.id, at: Date().addingTimeInterval(60)) }
        setup.model.apply(try setup.store.snapshot())

        #expect(OutboxNotice.text(for: setup.model) == "Couldn't send “Hello” yet. Fermata keeps trying.")
    }

    /// Final review I8: an address typed but not yet confirmed goes with the message.
    @Test func typedRecipientIsCommittedOnSend() throws {
        let setup = try Self.setUp()
        setup.compose.to = [Self.ana]
        setup.compose.pendingTo = "luka@example.test"

        #expect(setup.compose.send())

        #expect(try setup.store.draft(setup.draftID)?.to.map(\.address) == ["ana@example.test", "luka@example.test"])
    }

    @Test func sendNeedsARecipient() throws {
        let setup = try Self.setUp()
        setup.compose.pendingTo = "not an address"

        #expect(!setup.compose.send())

        #expect(try setup.queued().isEmpty)
        #expect(setup.compose.sendProblem == "Add at least one recipient.")
    }

    // MARK: Reopening drafts (final review I5)

    /// Owner's answer 4: Open Draft goes through the send desk's Edit. A failed send can't go, so
    /// its draft opens and the failed row stays for Dismiss.
    @Test func failedSendOffersItsDraft() throws {
        let setup = try Self.setUp()
        setup.compose.to = [Self.ana]
        setup.compose.send()
        let send = try #require(try setup.queued().first)
        try setup.store.markFailed(send.id, reason: "The server refused the change.")
        setup.model.apply(try setup.store.snapshot())
        try setup.showSends(at: Date())

        let id = try #require(OutboxNotice.sendToReopen(setup.model))
        #expect(id == send.id)
        #expect(SendActions(model: setup.model).edit(id) == setup.draftID)
        #expect(try setup.queued().map(\.id) == [send.id], "the failed row stays for Dismiss")
    }

    /// Owner's answer 4: on a send still being tried, Open Draft is the desk's Edit, which takes
    /// the retry back before the draft opens, so Send there can't make a second copy.
    @Test func stalledSendOpenDraftTakesTheRetryBack() throws {
        let setup = try Self.setUp()
        setup.compose.to = [Self.ana]
        setup.compose.send()
        let send = try #require(try setup.queued().first)
        for _ in 0..<3 { try setup.store.retryLater(send.id, at: Date().addingTimeInterval(60)) }
        setup.model.apply(try setup.store.snapshot())
        try setup.showSends(at: Date())

        let id = try #require(OutboxNotice.sendToReopen(setup.model))
        #expect(id == send.id)
        #expect(SendActions(model: setup.model).edit(id) == setup.draftID)
        #expect(try setup.queued().isEmpty, "the retry was taken back")
    }

    /// A message in Drafts opens its local draft when there is one (same Message-ID).
    @Test func editDraftOpensTheLocalDraft() throws {
        let setup = try Self.setUp()
        setup.compose.subject = "Plans"
        setup.compose.close()
        let header = try #require(setup.compose.messageIDHeader)
        let message = try Self.draftMessage(setup, header: header, subject: "Plans (server copy)")

        #expect(MailActions(model: setup.model).startEditingDraft(message) == setup.draftID)
    }

    /// R23: Edit Draft on the server copy of a waiting send's draft goes through the send desk's
    /// Edit, so the send never reads a draft being typed in. While the send waits Edit wins and
    /// the draft opens; once it has begun to go nothing opens, and the line says so.
    @Test func editDraftOnAWaitingSendGoesThroughEdit() throws {
        let setup = try Self.setUp()
        setup.compose.to = [Self.ana]
        setup.compose.subject = "Plans"
        #expect(setup.compose.send())
        let send = try #require(try setup.queued().first)
        let header = try #require(setup.compose.messageIDHeader)
        let message = try Self.draftMessage(setup, header: header, subject: "Plans (server copy)")
        try setup.showSends(at: send.createdAt)

        #expect(MailActions(model: setup.model).startEditingDraft(message) == setup.draftID)

        #expect(try setup.queued().isEmpty, "Edit took the send back")
    }

    @Test func editDraftOnASendThatBeganOpensNothing() throws {
        let setup = try Self.setUp()
        setup.compose.to = [Self.ana]
        setup.compose.subject = "Plans"
        #expect(setup.compose.send())
        let send = try #require(try setup.queued().first)
        let header = try #require(setup.compose.messageIDHeader)
        let message = try Self.draftMessage(setup, header: header, subject: "Plans (server copy)")
        try setup.store.markRunning(send.id)
        try setup.showSends(at: send.createdAt)

        #expect(MailActions(model: setup.model).startEditingDraft(message) == nil, "no window")

        #expect(try setup.queued().map(\.id) == [send.id], "the send goes on")
        #expect(setup.model.sendDesk.line == "“Plans” was already sent.")
    }

    /// Without a local draft (written on the phone, say) it starts one from the server copy,
    /// with the same Message-ID, so saving replaces that copy.
    @Test func editDraftFromTheServerStartsALocalOne() throws {
        let setup = try Self.setUp()
        let message = try Self.draftMessage(setup, header: "<phone@icloud.test>", subject: "From the phone")

        let id = try #require(MailActions(model: setup.model).startEditingDraft(message))

        let draft = try #require(try setup.store.draft(id))
        #expect(draft.messageIDHeader == "<phone@icloud.test>")
        #expect(draft.subject == "From the phone")
        #expect(draft.to.map(\.address) == ["ana@example.test"])
    }

    /// A message synced into the account's Drafts mailbox.
    static func draftMessage(_ setup: Setup, header: String, subject: String) throws -> Message {
        let drafts = Mailbox(id: UUID(), accountID: setup.account.id, name: "Drafts", role: .drafts, providerID: "Drafts", unreadCount: 0)
        let saved = try setup.store.saveMailboxes([drafts], for: setup.account.id)
        let incoming = IncomingMessage(
            remoteUID: "d-\(UUID())", messageIDHeader: header, inReplyTo: nil, references: [], providerThreadID: nil,
            from: EmailAddress(name: nil, address: setup.account.address), to: [ana], cc: [], subject: subject, snippet: "",
            date: Date(), isRead: true, isFlagged: false, listUnsubscribe: nil, listUnsubscribePost: nil, listID: nil, authentication: nil)
        try setup.store.apply(MailboxChanges(accountID: setup.account.id, mailboxID: try #require(saved.first).id, upserted: [incoming],
                                             removedRemoteUIDs: [], cursor: "c1", resyncGeneration: nil, finishesResync: false))
        setup.model.apply(try setup.store.snapshot())
        return try #require(setup.model.messages.first { $0.messageIDHeader == header })
    }

    /// Final review I6: a forward carries the original's attachments.
    @Test func forwardKeepsAttachments() async throws {
        let setup = try Self.setUp()
        let message = try Self.draftMessage(setup, header: "<invoice@example.test>", subject: "Invoice")
        let source = FileManager.default.temporaryDirectory.appending(path: "fermata-forward-\(UUID())", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: source, withIntermediateDirectories: true)
        let file = source.appending(path: "invoice.pdf")
        try Data("%PDF-".utf8).write(to: file)
        let attachment = FermataCore.Attachment(id: UUID(), messageID: message.id, filename: "invoice.pdf", mimeType: "application/pdf",
                                                byteCount: 5, localPath: file.path, partRef: "2")
        try setup.store.saveBody(MessageBody(id: UUID(), messageID: message.id, plainText: "See attached.", sanitizedHTML: nil),
                                 attachments: [attachment])
        setup.model.apply(try setup.store.snapshot())
        setup.model.navigator.selectedMessageID = message.id

        let draftID = try #require(MailActions(model: setup.model).startForward())
        let compose = ComposeModel.open(draftID: draftID, model: setup.model)
        await compose.attachForwardedFiles()

        #expect(compose.attachments.map(\.filename) == ["invoice.pdf"])
        #expect(compose.attachments.first.map { $0.localPath != file.path } == true, "a copy of its own")
    }
}
