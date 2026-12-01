import FermataCore
import Foundation
import Testing
@testable import Fermata

/// Task 2.2: the toolbar and the reading pane write actions to the outbox, and the list shows
/// them at once.
struct MailActionsTests {
    struct Setup {
        let test: TestController
        let model: AppModel
        let account: Account
        let messageID: Message.ID
        var store: MailStore { test.controller.store }

        func queued() throws -> [OutboxAction.Kind] {
            try store.outbox(account: account.id).map(\.kind)
        }
    }

    /// Store mode with one account, its INBOX and Archive, and one message in INBOX.
    static func setUp(read: Bool = false) throws -> Setup {
        let test = try TestController()
        let store = test.controller.store
        let account = iCloudAccount()
        try store.save(account)
        let inbox = Mailbox(id: UUID(), accountID: account.id, name: "INBOX", role: .inbox, providerID: "INBOX", unreadCount: 0)
        let archive = Mailbox(id: UUID(), accountID: account.id, name: "Archive", role: .archive, providerID: "Archive", unreadCount: 0)
        try store.saveMailboxes([inbox, archive], for: account.id)
        let incoming = IncomingMessage(
            remoteUID: "i-1", messageIDHeader: "<one@icloud.test>", inReplyTo: nil, references: [], providerThreadID: nil,
            from: EmailAddress(name: "Ana Novak", address: "ana@icloud.test"), to: [], cc: [], subject: "Q1 roadmap review",
            snippet: "", date: Date(), isRead: read, isFlagged: false, listUnsubscribe: nil, listUnsubscribePost: nil,
            listID: nil, authentication: nil)
        try store.apply(MailboxChanges(accountID: account.id, mailboxID: inbox.id, upserted: [incoming], removedRemoteUIDs: [],
                                       cursor: "c1", resyncGeneration: nil, finishesResync: false))
        let model = try fixtureModel()
        model.syncController = test.controller
        model.apply(try store.snapshot())
        return Setup(test: test, model: model, account: account, messageID: try #require(model.messages.first).id)
    }

    @Test func archiveEnqueuesOneActionAndUpdatesTheList() throws {
        let setup = try Self.setUp()

        MailActions(model: setup.model).archive([setup.messageID])

        #expect(try setup.queued() == [.archive(messageIDs: [setup.messageID])])
        setup.model.apply(try setup.store.snapshot())
        let rows = MessageListModel.rows(.allInboxes, filter: .all, model: setup.model)
        #expect(!rows.contains { $0.id == setup.messageID.uuidString })
    }

    @Test func toolbarActionsActOnTheSelection() throws {
        let setup = try Self.setUp()
        setup.model.navigator.selectedMessageID = setup.messageID
        let actions = MailActions(model: setup.model)

        actions.toggleFlag()
        actions.deleteSelection()

        #expect(try setup.queued() == [.flag(messageIDs: [setup.messageID], isFlagged: true), .delete(messageIDs: [setup.messageID])])
    }

    /// Plan call 5: shown in the reading pane means read.
    @Test func showingAMessageMarksItRead() throws {
        let unread = try Self.setUp()
        MailActions(model: unread.model).markShown(unread.messageID)
        #expect(try unread.queued() == [.markRead(messageIDs: [unread.messageID], isRead: true)])

        let read = try Self.setUp(read: true)
        MailActions(model: read.model).markShown(read.messageID)
        #expect(try read.queued().isEmpty)
    }

    @Test func failureShowsTheNotice() throws {
        let setup = try Self.setUp()
        MailActions(model: setup.model).archive([setup.messageID])
        let action = try #require(try setup.store.outbox(account: setup.account.id).first)
        try setup.store.markFailed(action.id, reason: "The server refused the change.")
        setup.model.apply(try setup.store.snapshot())

        #expect(OutboxNotice.text(for: setup.model) == "Couldn't archive “Q1 roadmap review”: The server refused the change.")

        MailActions(model: setup.model).dismissFailure()
        setup.model.apply(try setup.store.snapshot())
        #expect(OutboxNotice.text(for: setup.model) == nil)
    }

    /// Task 2.4: snooze is local (answer 2): a record in the store, no outbox action.
    @Test func snoozeHidesTheMessageUntilItsTime() throws {
        let setup = try Self.setUp()
        MailActions(model: setup.model).snooze([setup.messageID], until: Date().addingTimeInterval(3_600))

        #expect(try setup.store.snapshot().snoozes.count == 1)
        #expect(try setup.queued().isEmpty)
        setup.model.apply(try setup.store.snapshot())
        #expect(!MessageListModel.rows(.allInboxes, filter: .all, model: setup.model).contains { $0.id == setup.messageID.uuidString })
    }

    @Test func openingAReturnedMessageClearsItsSnooze() throws {
        let setup = try Self.setUp(read: true)
        try setup.store.snooze([setup.messageID], until: Date().addingTimeInterval(-60))
        setup.model.apply(try setup.store.snapshot())

        MailActions(model: setup.model).markShown(setup.messageID)

        #expect(try setup.store.snapshot().snoozes.isEmpty)
    }

    @Test func fixtureModeHasNoOutbox() throws {
        let model = try fixtureModel()
        let id = try #require(model.messages.first).id
        MailActions(model: model).archive([id])
        #expect(model.messages.contains { $0.id == id })
    }
}
