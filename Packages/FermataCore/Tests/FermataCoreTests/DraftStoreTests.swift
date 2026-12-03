import Foundation
import Testing
@testable import FermataCore

/// Task 2.4: drafts are their own records, and held actions say when they fall due.
struct DraftStoreTests {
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

    @Test func draftRoundTrips() throws {
        let draft = Draft(
            id: UUID(), accountID: account.id, messageIDHeader: "<d1@example.test>",
            to: [EmailAddress(name: "Ana Novak", address: "ana@example.test")], cc: [], bcc: [EmailAddress(name: nil, address: "b@example.test")],
            subject: "Poročilo", html: "<p>Hi</p>", plainText: "Hi",
            attachments: [DraftAttachment(id: UUID(), filename: "a.pdf", mimeType: "application/pdf", byteCount: 3, localPath: "/tmp/a.pdf")],
            inReplyTo: "<p@example.test>", references: ["<r@example.test>", "<p@example.test>"], modifiedAt: Self.now)

        try store.save(draft)
        #expect(try store.draft(draft.id) == draft)
        try store.deleteDraft(draft.id)
        #expect(try store.draft(draft.id) == nil)
    }

    @Test func draftIsFermataOnlyState() {
        #expect(AppDatabase.fermataOnlyTables.contains("draft"))
    }

    @Test func nextDueNamesTheEarliestHeldAction() throws {
        func held(_ seconds: TimeInterval) -> OutboxAction {
            OutboxAction(id: UUID(), accountID: account.id, kind: .send(draftID: UUID()), origin: .user, needsApproval: false,
                         approvedAt: nil, state: .queued, createdAt: Self.now, modifiedAt: Self.now, notBefore: Self.now.addingTimeInterval(seconds))
        }
        try store.enqueue(held(30))
        try store.enqueue(held(10))
        #expect(try store.nextDue(account: account.id) == Self.now.addingTimeInterval(10))
        _ = try store.claimNext(account: account.id, now: Self.now.addingTimeInterval(10))
        #expect(try store.nextDue(account: account.id) == Self.now.addingTimeInterval(30), "a claimed action no longer waits")
        _ = try store.claimNext(account: account.id, now: Self.now.addingTimeInterval(30))
        #expect(try store.nextDue(account: account.id) == nil)
    }
}
