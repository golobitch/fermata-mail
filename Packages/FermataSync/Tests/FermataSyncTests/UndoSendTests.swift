import FermataCore
import Foundation
import Testing
@testable import FermataSync

/// Task 2.4: a send waits 10 s in the outbox, so it can be undone; quitting inside the window
/// sends it on the next launch, once (RF2-3).
@Suite(.timeLimit(.minutes(1)))
struct UndoSendTests {
    static let start = Date(timeIntervalSince1970: 1_796_000_000)

    let store: MailStore
    let account: Account
    let clock = ManualClock()

    init() throws {
        store = MailStore(try AppDatabase.inMemory())
        account = SyncEngineTests.account("Personal")
        try store.save(account)
    }

    /// The runner's wall clock follows the manual clock.
    func now() -> Date {
        Self.start.addingTimeInterval(clock.now.offset / .seconds(1))
    }

    func runner(_ backend: FakeMailBackend) -> OutboxRunner {
        let clock = clock
        return OutboxRunner(accountID: account.id, store: store, backend: backend, clock: clock,
                            now: { Self.start.addingTimeInterval(clock.now.offset / .seconds(1)) })
    }

    /// A saved draft and its send, held for the undo window.
    func queueSend() throws -> (Draft, OutboxAction) {
        let draft = Draft(id: UUID(), accountID: account.id, messageIDHeader: "<d1@example.test>",
                          to: [EmailAddress(name: "Ana Novak", address: "ana@example.test")], cc: [], bcc: [],
                          subject: "Hello", html: "", plainText: "Hi", attachments: [], inReplyTo: nil, references: [],
                          modifiedAt: Self.start)
        try store.save(draft)
        let send = OutboxAction(id: UUID(), accountID: account.id, kind: .send(draftID: draft.id), origin: .user, needsApproval: false,
                                approvedAt: nil, state: .queued, createdAt: Self.start, modifiedAt: Self.start,
                                notBefore: Self.start.addingTimeInterval(Policy.undoSendWindow / .seconds(1)))
        try store.enqueue(send)
        return (draft, send)
    }

    @Test func sendWaitsTenSeconds() async throws {
        let backend = FakeMailBackend(accountID: account.id, mailboxes: ["INBOX"])
        let (draft, _) = try queueSend()
        let runner = runner(backend)
        await runner.start()

        let clock = clock
        #expect(try await eventually("waiting out the window") { clock.hasSleeper(endingIn: .seconds(10)) })
        clock.advance(by: .milliseconds(9_900))
        try await Task.sleep(for: .milliseconds(50))
        #expect(await backend.sent.isEmpty)
        clock.advance(by: .milliseconds(100))

        #expect(try await eventually("sent") { await backend.sent.count == 1 })
        let message = try #require(await backend.sent.first)
        #expect(message.messageIDHeader == draft.messageIDHeader)
        #expect(message.recipients.map(\.address) == ["ana@example.test"])
        #expect(message.from.address == account.address)
        await runner.stop()
    }

    @Test func undoInsideTheWindowNeverSends() async throws {
        let backend = FakeMailBackend(accountID: account.id, mailboxes: ["INBOX"])
        let (draft, send) = try queueSend()
        let runner = runner(backend)
        await runner.start()
        let clock = clock
        #expect(try await eventually("waiting out the window") { clock.hasSleeper(endingIn: .seconds(10)) })
        clock.advance(by: .milliseconds(9_900))

        #expect(try store.cancel(send.id))
        clock.advance(by: .seconds(60))
        try await Task.sleep(for: .milliseconds(50))

        #expect(await backend.sent.isEmpty)
        #expect(try store.draft(draft.id) == draft, "the draft stays, to edit again")
        await runner.stop()
    }

    @Test func undoAfterTheWindowIsRefused() async throws {
        let backend = FakeMailBackend(accountID: account.id, mailboxes: ["INBOX"])
        let (_, send) = try queueSend()
        clock.advance(by: .seconds(10))

        try await runner(backend).runNext()

        #expect(try !store.cancel(send.id))
        #expect(await backend.sent.count == 1)
    }

    /// RF2-3: the app quits 5 s in; the next launch sends it, once.
    @Test func quitInsideTheWindowSendsOnNextLaunchOnce() async throws {
        let backend = FakeMailBackend(accountID: account.id, mailboxes: ["INBOX"])
        _ = try queueSend()
        let first = runner(backend)
        await first.start()
        let clock = clock
        #expect(try await eventually("waiting out the window") { clock.hasSleeper(endingIn: .seconds(10)) })
        clock.advance(by: .seconds(5))
        await first.stop()

        clock.advance(by: .seconds(55))
        let second = runner(backend)
        await second.start()

        #expect(try await eventually("sent") { await backend.sent.count == 1 })
        try await Task.sleep(for: .milliseconds(50))
        #expect(await backend.sent.count == 1)
        await second.stop()
    }

    @Test func sentDraftLeavesDraftsAndTheStore() async throws {
        let backend = FakeMailBackend(accountID: account.id, mailboxes: ["INBOX"])
        let (draft, _) = try queueSend()
        clock.advance(by: .seconds(10))

        try await runner(backend).runNext()

        #expect(try store.draft(draft.id) == nil)
        #expect(await backend.applied == [.deleteDraft(messageIDHeader: draft.messageIDHeader)])
    }

    @Test func missingDraftFailsWithAReason() async throws {
        let backend = FakeMailBackend(accountID: account.id, mailboxes: ["INBOX"])
        let (draft, send) = try queueSend()
        try store.deleteDraft(draft.id)
        clock.advance(by: .seconds(10))

        try await runner(backend).runNext()

        #expect(try store.outbox(account: account.id).first { $0.id == send.id }?.state == .failed(reason: "This draft is no longer there."))
        #expect(await backend.sent.isEmpty)
    }
}
