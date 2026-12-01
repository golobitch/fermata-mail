import Foundation
import Testing
@testable import FermataCore

/// Task 2.4: snoozes are local and keyed by Message-ID (answer 2).
struct SnoozeStoreTests {
    static let now = MailStoreTests.now
    let store: MailStore
    let account = MailStoreTests.account()
    let inbox: Mailbox

    init() throws {
        store = MailStore(try AppDatabase.inMemory())
        try store.save(account)
        inbox = MailStoreTests.inbox(account)
        try store.saveMailboxes([inbox], for: account.id)
        try store.apply(MailStoreTests.changes(account, inbox, [MailStoreTests.incoming("u1", header: "<one@example.test>")], cursor: "c1"))
    }

    func message() throws -> Message { try #require(try store.snapshot().messages.first) }

    @Test func snoozeIsKeyedByMessageIDAndReplaced() throws {
        let id = try message().id
        try store.snooze([id], until: Self.now.addingTimeInterval(3_600))
        try store.snooze([id], until: Self.now.addingTimeInterval(7_200))

        let snoozes = try store.snapshot().snoozes
        #expect(snoozes.map(\.messageIDHeader) == ["<one@example.test>"])
        #expect(snoozes.first?.until == Self.now.addingTimeInterval(7_200))
        try store.unsnooze([id])
        #expect(try store.snapshot().snoozes.isEmpty)
    }

    /// RF-2: a full resync rebuilds the copies; the snooze still names the message.
    @Test func snoozeSurvivesAFullResync() throws {
        let id = try message().id
        try store.snooze([id], until: Self.now.addingTimeInterval(3_600))
        let generation = try store.beginFullPass(account: account.id, mailbox: inbox.id)
        try store.apply(MailboxChanges(accountID: account.id, mailboxID: inbox.id,
                                       upserted: [MailStoreTests.incoming("n1", header: "<one@example.test>")],
                                       removedRemoteUIDs: [], cursor: "c2", resyncGeneration: generation, finishesResync: true))

        #expect(try store.snapshot().snoozes.map(\.messageIDHeader) == [try message().messageIDHeader])
    }

    @Test func returnedSnoozeIsClearedOnlyOnceDue() throws {
        let id = try message().id
        try store.snooze([id], until: Self.now.addingTimeInterval(3_600))
        try store.clearReturnedSnooze(of: id, now: Self.now)
        #expect(try store.snapshot().snoozes.count == 1, "not due yet")

        try store.clearReturnedSnooze(of: id, now: Self.now.addingTimeInterval(3_600))
        #expect(try store.snapshot().snoozes.isEmpty)
    }
}
