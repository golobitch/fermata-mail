import AppKit
import FermataCore
import Foundation
import Testing
@testable import Fermata

/// Task 2.5b: in store mode Compose edits a real draft: saved as you type, saved to the server
/// on close, sent after the undo window.
struct ComposeDraftTests {
    struct Setup {
        let test: TestController
        let model: AppModel
        let compose: ComposeModel
        let account: Account
        var store: MailStore { test.controller.store }
        var draftID: Draft.ID { compose.draftID! }

        func queued() throws -> [OutboxAction] { try store.outbox(account: account.id) }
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
        #expect(setup.model.pendingSend?.draftID == setup.draftID)
    }

    @Test func undoKeepsTheDraftToReopen() throws {
        let setup = try Self.setUp()
        setup.compose.to = [Self.ana]
        setup.compose.send()

        #expect(SendUndo.undo(setup.model) == setup.draftID)
        #expect(try setup.queued().isEmpty)
        #expect(try setup.store.draft(setup.draftID) != nil)
        #expect(setup.model.pendingSend == nil)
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
}
