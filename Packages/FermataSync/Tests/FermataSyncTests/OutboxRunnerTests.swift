import FermataCore
import Foundation
import Testing
@testable import FermataSync

/// Task 2.2: the outbox runner replays queued actions through the backend, in order, once.
@Suite(.timeLimit(.minutes(1)))
struct OutboxRunnerTests {
    struct Refusal: Error {}

    let store: MailStore
    let account: Account

    init() throws {
        store = MailStore(try AppDatabase.inMemory())
        account = SyncEngineTests.account("Personal")
        try store.save(account)
    }

    func backend() -> FakeMailBackend {
        FakeMailBackend(accountID: account.id, mailboxes: ["INBOX", "Archive"], roles: ["Archive": .archive])
    }

    func worker(_ backend: FakeMailBackend) -> AccountWorker {
        AccountWorker(accountID: account.id, backend: backend, store: store, parseBody: SyncEngineTests.parse,
                      clock: ManualClock(), pollInterval: .seconds(300))
    }

    /// One pass that puts these messages in INBOX.
    func synced(_ backend: FakeMailBackend, _ messages: [IncomingMessage]) async throws {
        await backend.script("INBOX", SyncEngineTests.batch(messages, cursor: "c1"))
        try await worker(backend).runPass()
    }

    func runner(_ backend: FakeMailBackend, clock: ManualClock = ManualClock()) -> OutboxRunner {
        OutboxRunner(accountID: account.id, store: store, backend: backend, clock: clock)
    }

    func action(_ kind: OutboxAction.Kind) -> OutboxAction {
        OutboxAction(id: UUID(), accountID: account.id, kind: kind, origin: .user, needsApproval: false, approvedAt: nil,
                     state: .queued, createdAt: Date(), modifiedAt: Date())
    }

    func message(_ header: String) throws -> Message {
        try #require(try store.snapshot().messages.first { $0.messageIDHeader == header })
    }

    func mailbox(_ name: String) throws -> Mailbox {
        try #require(try store.snapshot().mailboxes.first { $0.name == name })
    }

    func states() throws -> [OutboxAction.State] {
        try store.outbox(account: account.id).map(\.state)
    }

    static let toArchive = RemoteMailbox.ID(rawValue: "Archive")

    @Test func replayingADoneActionIsANoOp() async throws {
        let backend = backend()
        try await synced(backend, [SyncEngineTests.mail("i-1", header: "<one>")])
        let done = action(.archive(messageIDs: [try message("<one>").id]))
        try store.enqueue(done)
        try store.markDone(done.id)

        #expect(try await runner(backend).runNext() == false)
        #expect(await backend.applied.isEmpty)
    }

    /// The app quit mid-run, before or after the server did the move. Run again, the move
    /// happens once.
    @Test(arguments: [false, true])
    func actionInterruptedMidRunCompletesOnce(serverHadDoneIt: Bool) async throws {
        let backend = backend()
        try await synced(backend, [SyncEngineTests.mail("i-1", header: "<one>")])
        let archive = action(.archive(messageIDs: [try message("<one>").id]))
        try store.enqueue(archive)
        try store.markRunning(archive.id)
        if serverHadDoneIt { await backend.preApply(.move([RemoteMessage.ID(rawValue: "i-1")], to: Self.toArchive)) }

        let runner = runner(backend)
        await runner.start()
        let store = store, account = account
        #expect(try await eventually("done") { try store.outbox(account: account.id).first?.state == .done })
        await runner.stop()

        #expect(await backend.moveEffects == 1)
    }

    /// RF2-1: the server still shows the message in INBOX while the archive waits; the screen
    /// keeps it archived, and the pass after the move leaves it in Archive, the same row.
    @Test func syncPassDuringAPendingArchiveKeepsItArchived() async throws {
        let backend = backend()
        await backend.script("INBOX",
            SyncEngineTests.batch([SyncEngineTests.mail("i-1", header: "<one>")], cursor: "c1"),
            SyncEngineTests.batch([], cursor: "c2"),
            SyncEngineTests.batch([], removed: ["i-1"], cursor: "c3"))
        await backend.script("Archive",
            SyncEngineTests.batch([], cursor: "a1"),
            SyncEngineTests.batch([], cursor: "a2"),
            SyncEngineTests.batch([SyncEngineTests.mail("a-9", header: "<one>")], cursor: "a3"))
        let worker = worker(backend)
        try await worker.runPass()
        let id = try message("<one>").id
        try store.enqueue(action(.archive(messageIDs: [id])))

        try await worker.runPass()
        #expect(try message("<one>").mailboxIDs == [try mailbox("Archive").id], "still archived on screen")

        try await runner(backend).runNext()
        try await worker.runPass()
        let after = try message("<one>")
        #expect(after.id == id)
        #expect(after.mailboxIDs == [try mailbox("Archive").id])
    }

    @Test func actionsQueuedOfflineApplyInOrderAfterReconnect() async throws {
        let backend = backend()
        try await synced(backend, ["<one>", "<two>", "<three>"].enumerated().map { SyncEngineTests.mail("i-\($0.offset + 1)", header: $0.element) })
        await backend.scriptApply(.failure(SyncEngineTests.lost))
        for kind: OutboxAction.Kind in [
            .archive(messageIDs: [try message("<one>").id]),
            .flag(messageIDs: [try message("<two>").id], isFlagged: true),
            .markRead(messageIDs: [try message("<three>").id], isRead: true),
        ] { try store.enqueue(action(kind)) }
        let clock = ManualClock()

        let offline = runner(backend, clock: clock)
        await offline.start()
        #expect(try await eventually("backing off") { clock.hasSleeper(endingIn: .seconds(1)) })
        await offline.stop()
        #expect(try states() == [.queued, .queued, .queued])
        #expect(try store.outbox(account: account.id).first?.attempts == 1)

        let online = runner(backend, clock: clock)
        await online.start()
        let store = store, account = account
        #expect(try await eventually("all applied") { try store.outbox(account: account.id).allSatisfy { $0.state == .done } })
        await online.stop()
        let one = RemoteMessage.ID(rawValue: "i-1")
        #expect(await backend.applied == [
            .move([one], to: Self.toArchive),
            .move([one], to: Self.toArchive),
            .setFlagged(true, [RemoteMessage.ID(rawValue: "i-2")]),
            .setSeen(true, [RemoteMessage.ID(rawValue: "i-3")]),
        ])
    }

    @Test func permanentFailureIsRecordedOnce() async throws {
        let backend = backend()
        try await synced(backend, [SyncEngineTests.mail("i-1", header: "<one>")])
        await backend.scriptApply(.failure(.permanent(underlying: Refusal())))
        try store.enqueue(action(.archive(messageIDs: [try message("<one>").id])))
        let runner = runner(backend)

        #expect(try await runner.runNext())
        #expect(try states() == [.failed(reason: "The server refused the change.")])
        #expect(try await runner.runNext() == false)
        #expect(await backend.applied.count == 1)
    }

    @Test func archiveWithoutAnArchiveMailboxFailsWithAReason() async throws {
        let backend = FakeMailBackend(accountID: account.id, mailboxes: ["INBOX"])
        try await synced(backend, [SyncEngineTests.mail("i-1", header: "<one>")])
        try store.enqueue(action(.archive(messageIDs: [try message("<one>").id])))

        try await runner(backend).runNext()

        #expect(try states() == [.failed(reason: "This account has no Archive mailbox.")])
        #expect(await backend.applied.isEmpty)
    }

    @Test func needsSignInStopsTheRunner() async throws {
        let backend = backend()
        try await synced(backend, [SyncEngineTests.mail("i-1", header: "<one>")])
        await backend.scriptApply(.failure(.needsSignIn))
        try store.enqueue(action(.archive(messageIDs: [try message("<one>").id])))
        let runner = runner(backend)
        await runner.start()

        let store = store, account = account
        #expect(try await eventually("needs sign-in") { try store.accounts().first?.syncStatus == .needsSignIn })
        #expect(try states() == [.queued], "kept for after signing in")
        await runner.stop()
    }

    /// The engine runs each account's outbox and refreshes the account after an action.
    @Test func engineRunsTheOutboxAndRefreshes() async throws {
        let backend = backend()
        try await synced(backend, [SyncEngineTests.mail("i-1", header: "<one>")])
        let engine = SyncEngine(store: store, backend: { _ in backend }, parseBody: SyncEngineTests.parse, clock: ManualClock())
        await engine.start()
        let store = store, account = account
        #expect(try await eventually("first pass") { await backend.listCalls == 2 })

        try store.enqueue(action(.archive(messageIDs: [try message("<one>").id])))
        await engine.outboxChanged(account: account.id)

        #expect(try await eventually("archived") { try store.outbox(account: account.id).first?.state == .done })
        #expect(try await eventually("refreshed") { await backend.listCalls == 3 })
        await engine.stop()
    }

    // MARK: Stuck actions (final review I3)

    /// A send that can't get through (port 465 blocked, say) waits on its own retry time, so the
    /// archive queued after it still reaches the server.
    @Test func aSendThatKeepsFailingDoesNotHoldUpOthers() async throws {
        let backend = backend()
        try await synced(backend, [SyncEngineTests.mail("i-1", header: "<one>")])
        await backend.scriptSend(.failure(SyncEngineTests.lost))
        let draft = Draft(id: UUID(), accountID: account.id, messageIDHeader: "<d1@example.test>", to: [], cc: [], bcc: [],
                          subject: "Hello", html: "", plainText: "Hi", attachments: [], inReplyTo: nil, references: [], modifiedAt: Date())
        try store.save(draft)
        try store.enqueue(action(.send(draftID: draft.id)))
        try store.enqueue(action(.archive(messageIDs: [try message("<one>").id])))
        let runner = runner(backend)

        #expect(try await runner.runNext(), "the failed send is set aside without the runner backing off")
        try await runner.runNext()

        let states = try store.outbox(account: account.id)
        #expect(states.map(\.state) == [.queued, .done])
        #expect(states.first?.attempts == 1)
        #expect(states.first?.notBefore.map { $0 > Date() } == true, "the send waits its own turn")
    }

    /// New work doesn't wait out a backoff that an earlier failure started.
    @Test func wakeCutsTheBackoffShort() async throws {
        let backend = backend()
        try await synced(backend, [SyncEngineTests.mail("i-1", header: "<one>"), SyncEngineTests.mail("i-2", header: "<two>")])
        await backend.scriptApply(.failure(SyncEngineTests.lost))
        try store.enqueue(action(.flag(messageIDs: [try message("<one>").id], isFlagged: true)))
        let clock = ManualClock()
        let runner = runner(backend, clock: clock)
        await runner.start()
        #expect(try await eventually("backing off") { clock.hasSleeper(endingIn: .seconds(1)) })

        try store.enqueue(action(.flag(messageIDs: [try message("<two>").id], isFlagged: true)))
        await runner.wake()

        let store = store, account = account
        #expect(try await eventually("both applied without the clock moving") {
            try store.outbox(account: account.id).allSatisfy { $0.state == .done }
        })
        await runner.stop()
    }
}
