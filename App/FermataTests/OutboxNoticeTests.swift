import FermataCore
import Foundation
import Testing
@testable import Fermata
@testable import FermataScreens

/// Task 2.2: a failed action shows its notice until dismissed. The rest of MailActions is
/// tested in FermataScreens; this test reads `OutboxNotice`, which lives with its view here.
struct OutboxNoticeTests {
    struct Setup {
        let test: TestController
        let model: AppModel
        let account: Account
        let messageID: Message.ID
        var store: MailStore { test.controller.store }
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
}
