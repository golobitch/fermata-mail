import FermataCore
import Foundation
import Testing
@testable import FermataScreens

/// Task 2.2: the toolbar and the reading pane write actions to the outbox, and the list shows
/// them at once.
struct MailActionsTests {
    struct Setup {
        let test: TestController
        let model: AppModel
        let account: Account
        let messageID: Message.ID
        /// Every message, in the order the store was given them.
        let messageIDs: [Message.ID]
        var store: MailStore { test.controller.store }

        func queued() throws -> [OutboxAction.Kind] {
            try store.outbox(account: account.id).map(\.kind)
        }
    }

    /// Store mode with one account, its INBOX and Archive, and `count` messages in INBOX.
    static func setUp(read: Bool = false, count: Int = 1) throws -> Setup {
        let test = try TestController()
        let store = test.controller.store
        let account = iCloudAccount()
        try store.save(account)
        let inbox = Mailbox(id: UUID(), accountID: account.id, name: "INBOX", role: .inbox, providerID: "INBOX", unreadCount: 0)
        let archive = Mailbox(id: UUID(), accountID: account.id, name: "Archive", role: .archive, providerID: "Archive", unreadCount: 0)
        try store.saveMailboxes([inbox, archive], for: account.id)
        let incoming = (1...count).map { number in
            IncomingMessage(
                remoteUID: "i-\(number)", messageIDHeader: "<\(number)@icloud.test>", inReplyTo: nil, references: [],
                providerThreadID: nil, from: EmailAddress(name: "Ana Novak", address: "ana@icloud.test"), to: [], cc: [],
                subject: number == 1 ? "Q1 roadmap review" : "Message \(number)", snippet: "",
                date: Date().addingTimeInterval(TimeInterval(-60 * number)), isRead: read, isFlagged: false,
                listUnsubscribe: nil, listUnsubscribePost: nil, listID: nil, authentication: nil)
        }
        try store.apply(MailboxChanges(accountID: account.id, mailboxID: inbox.id, upserted: incoming, removedRemoteUIDs: [],
                                       cursor: "c1", resyncGeneration: nil, finishesResync: false))
        let model = try fixtureModel()
        model.syncController = test.controller
        model.apply(try store.snapshot())
        let ids = incoming.compactMap { message in model.messages.first { $0.subject == message.subject }?.id }
        return Setup(test: test, model: model, account: account, messageID: try #require(ids.first), messageIDs: ids)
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
