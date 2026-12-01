import Foundation
import Testing
@testable import FermataCore

/// Task 2.2 (plan call 1): pending actions are laid over the synced state in the snapshot.
struct OutboxOverlayTests {
    let store: MailStore
    let account = MailStoreTests.account()
    let inbox: Mailbox
    let archive: Mailbox
    let trash: Mailbox

    init() throws {
        store = MailStore(try AppDatabase.inMemory())
        try store.save(account)
        inbox = MailStoreTests.inbox(account)
        archive = Mailbox(id: UUID(), accountID: account.id, name: "Archive", role: .archive, providerID: "Archive", unreadCount: 0)
        trash = Mailbox(id: UUID(), accountID: account.id, name: "Deleted Messages", role: .trash, providerID: "Deleted Messages", unreadCount: 0)
        try store.saveMailboxes([inbox, archive, trash], for: account.id)
        var one = MailStoreTests.incoming("i-1", header: "<one@example.test>")
        one.isFlagged = false
        var two = MailStoreTests.incoming("i-2", header: "<two@example.test>")
        two.isFlagged = false
        try store.apply(MailStoreTests.changes(account, inbox, [one, two], cursor: "c1"))
    }

    func message(_ header: String) throws -> Message {
        try #require(try store.snapshot().messages.first { $0.messageIDHeader == header })
    }

    func action(_ kind: OutboxAction.Kind, needsApproval: Bool = false) -> OutboxAction {
        OutboxAction(id: UUID(), accountID: account.id, kind: kind, origin: needsApproval ? .agent(clientID: UUID()) : .user,
                     needsApproval: needsApproval, approvedAt: nil, state: .queued,
                     createdAt: MailStoreTests.now, modifiedAt: MailStoreTests.now)
    }

    func unread(_ mailbox: Mailbox) throws -> Int? {
        try store.snapshot().mailboxes.first { $0.id == mailbox.id }?.unreadCount
    }

    @Test func pendingArchiveHidesTheMessageFromItsInbox() throws {
        let one = try message("<one@example.test>")
        try store.enqueue(action(.archive(messageIDs: [one.id])))

        #expect(try message("<one@example.test>").mailboxIDs == [archive.id])
        #expect(try unread(inbox) == 1)
    }

    @Test func pendingDeleteMovesItToTrash() throws {
        let one = try message("<one@example.test>")
        try store.enqueue(action(.delete(messageIDs: [one.id])))

        #expect(try message("<one@example.test>").mailboxIDs == [trash.id])
    }

    @Test func pendingFlagAndReadShowAtOnce() throws {
        let one = try message("<one@example.test>")
        try store.enqueue(action(.flag(messageIDs: [one.id], isFlagged: true)))
        try store.enqueue(action(.markRead(messageIDs: [one.id], isRead: true)))

        let shown = try message("<one@example.test>")
        #expect(shown.isFlagged && shown.isRead)
        #expect(try unread(inbox) == 1)
    }

    @Test func awaitingApprovalChangesNothing() throws {
        let one = try message("<one@example.test>")
        try store.enqueue(action(.archive(messageIDs: [one.id]), needsApproval: true))

        #expect(try message("<one@example.test>").mailboxIDs == [inbox.id])
    }

    @Test func failedActionNoLongerShows() throws {
        let one = try message("<one@example.test>")
        let archiving = action(.archive(messageIDs: [one.id]))
        try store.enqueue(archiving)
        try store.markFailed(archiving.id, reason: "The server refused the change.")

        #expect(try message("<one@example.test>").mailboxIDs == [inbox.id])
        #expect(try store.snapshot().failedActions.map(\.id) == [archiving.id])
    }

    @Test func confirmedResultOutlivesTheAction() throws {
        let one = try message("<one@example.test>")
        let archiving = action(.archive(messageIDs: [one.id]))
        let flagging = action(.flag(messageIDs: [one.id], isFlagged: true))
        try store.enqueue(archiving)
        try store.enqueue(flagging)

        try store.markDone(archiving.id)
        try store.markDone(flagging.id)

        let shown = try message("<one@example.test>")
        #expect(!shown.mailboxIDs.contains(inbox.id), "the inbox copy is gone; the Archive copy arrives with the next pass")
        #expect(shown.isFlagged)
    }

    @Test func copiesNameEachMailboxAndUID() throws {
        let one = try message("<one@example.test>")
        let copies = try store.copies(of: one.id)
        #expect(copies == [MessageCopy(mailbox: inbox, remoteUID: "i-1")])
        #expect(try store.mailboxes(account: account.id).map(\.id) == [inbox.id, archive.id, trash.id])
    }
}
