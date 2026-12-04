import FermataCore
import Foundation
import SQLite3
import Synchronization
import Testing
@testable import FermataSync

/// Task 2.4 and the send delay: a send waits its delay in the outbox, so it can be undone;
/// quitting inside the delay sends it on the next launch, once (RF2-3). Undo, Send now and the
/// runner each win or lose against the send as it starts, and nothing goes twice (spec section
/// 14, "Exactly once").
@Suite(.timeLimit(.minutes(1)))
struct SendDelayTests {
    static let start = Date(timeIntervalSince1970: 1_796_000_000)
    static let delay = Duration.seconds(Policy.defaultSendDelay)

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

    func runner(_ backend: FakeMailBackend, store: MailStore? = nil) -> OutboxRunner {
        let clock = clock
        return OutboxRunner(accountID: account.id, store: store ?? self.store, backend: backend, clock: clock,
                            now: { Self.start.addingTimeInterval(clock.now.offset / .seconds(1)) })
    }

    /// A saved draft and its send, due `delay` seconds from now.
    func queueSend(
        delay: Int = Policy.defaultSendDelay, header: String = "<d1@example.test>", attachments: [DraftAttachment] = [],
        in store: MailStore? = nil
    ) throws -> (Draft, OutboxAction.ID) {
        let store = store ?? self.store
        let draft = Draft(id: UUID(), accountID: account.id, messageIDHeader: header,
                          to: [EmailAddress(name: "Ana Novak", address: "ana@example.test")], cc: [], bcc: [],
                          subject: "Hello", html: "", plainText: "Hi", attachments: attachments, inReplyTo: nil, references: [],
                          modifiedAt: now())
        try store.save(draft)
        let send = try #require(try store.enqueueSend(draftID: draft.id, account: account.id, origin: .user, needsApproval: false,
                                                      at: now(), delay: delay))
        return (draft, send)
    }

    /// Waits until the runner has finished what it claimed: it runs one action at a time, in
    /// queue order, so a no-op queued now is done only after that.
    func caughtUp(_ runner: OutboxRunner) async throws {
        let marker = OutboxAction(id: UUID(), accountID: account.id, kind: .markRead(messageIDs: [], isRead: true), origin: .user,
                                  needsApproval: false, approvedAt: nil, state: .queued, createdAt: now(), modifiedAt: now())
        try store.enqueue(marker)
        await runner.wake()
        let store = store, account = account
        #expect(try await eventually("the runner caught up") {
            try store.outbox(account: account.id).first { $0.id == marker.id }?.state == .done
        })
    }

    func state(of send: OutboxAction.ID, in store: MailStore? = nil) throws -> OutboxAction.State? {
        try (store ?? self.store).outbox(account: account.id).first { $0.id == send }?.state
    }

    @Test func sendWaitsTenSeconds() async throws {
        let backend = FakeMailBackend(accountID: account.id, mailboxes: ["INBOX"])
        let (draft, _) = try queueSend()
        let runner = runner(backend)
        await runner.start()

        let clock = clock
        #expect(try await eventually("waiting out the delay") { clock.hasSleeper(endingIn: Self.delay) })
        clock.advance(by: Self.delay - .milliseconds(100))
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

    /// Owner's decision (2026-12-02): mail goes out under the account's sender name.
    @Test func sendCarriesTheSenderName() async throws {
        try store.setSenderName("Maja Kranjc", for: account.id)
        let backend = FakeMailBackend(accountID: account.id, mailboxes: ["INBOX"])
        _ = try queueSend()
        let runner = runner(backend)
        await runner.start()

        let clock = clock
        #expect(try await eventually("waiting out the delay") { clock.hasSleeper(endingIn: Self.delay) })
        clock.advance(by: Self.delay)

        #expect(try await eventually("sent") { await backend.sent.count == 1 })
        let message = try #require(await backend.sent.first)
        #expect(message.from == EmailAddress(name: "Maja Kranjc", address: account.address))
        #expect(String(decoding: message.bytes, as: UTF8.self).contains("From: Maja Kranjc <\(account.address)>\r\n"))
        await runner.stop()
    }

    /// RF-S1: Undo a moment before the time wins. Nothing goes, and the draft stays to edit.
    @Test func undoJustBeforeTheTimeWins() async throws {
        let backend = FakeMailBackend(accountID: account.id, mailboxes: ["INBOX"])
        let (draft, send) = try queueSend()
        let runner = runner(backend)
        await runner.start()
        let clock = clock
        #expect(try await eventually("waiting out the delay") { clock.hasSleeper(endingIn: Self.delay) })
        clock.advance(by: Self.delay - .milliseconds(1))

        #expect(try store.withdrawSend(send) == .withdrawn(draftID: draft.id))
        clock.advance(by: .milliseconds(1))
        try await caughtUp(runner)

        #expect(await backend.sendCalls.isEmpty)
        #expect(try store.draft(draft.id) == draft, "the draft stays, to edit again")
        await runner.stop()
    }

    /// RF-S1: once the runner is inside `send`, Undo loses and says so. The message goes once.
    @Test func undoAtTheInstantLoses() async throws {
        let backend = FakeMailBackend(accountID: account.id, mailboxes: ["INBOX"])
        await backend.holdSends()
        let (_, send) = try queueSend()
        let runner = runner(backend)
        await runner.start()
        let clock = clock
        #expect(try await eventually("waiting out the delay") { clock.hasSleeper(endingIn: Self.delay) })
        clock.advance(by: Self.delay)
        #expect(try await eventually("inside send") { await backend.sendsHeld == 1 })

        #expect(try store.withdrawSend(send) == .started)
        await backend.releaseSends()
        try await caughtUp(runner)

        #expect(await backend.sendCalls.count == 1)
        #expect(await backend.sent.count == 1)
        #expect(try state(of: send) == .done)
        await runner.stop()
    }

    /// RF-S1: the time comes and Undo is pressed together, a hundred times. Each round exactly
    /// one wins: the message went once and Undo says it had started, or nothing went. The
    /// runner needs a few hops to wake, so Undo waits 0 to 15 yields, which gives each side
    /// some of the rounds.
    @Test func theRaceSendsOnce() async throws {
        let backend = FakeMailBackend(accountID: account.id, mailboxes: ["INBOX"])
        let runner = runner(backend)
        await runner.start()
        let clock = clock, store = store

        for round in 0..<100 {
            let (draft, send) = try queueSend(header: "<round-\(round)@example.test>")
            await runner.wake()
            #expect(try await eventually("round \(round): waiting out the delay") { clock.hasSleeper(endingIn: Self.delay) })

            async let due: Void = clock.advance(by: Self.delay)
            async let withdrawal = {
                for _ in 0..<(round % 16) { await Task.yield() }
                return try store.withdrawSend(send)
            }()
            let answer = try await withdrawal
            await due
            try await caughtUp(runner)

            let calls = await backend.sendCalls.filter { $0.messageIDHeader == draft.messageIDHeader }.count
            switch answer {
            case .started:
                #expect(calls == 1, "round \(round): Undo lost, so the message went, once")
                #expect(try state(of: send) == .done, "round \(round)")
            case .withdrawn(let draftID):
                #expect(draftID == draft.id, "round \(round)")
                #expect(calls == 0, "round \(round): Undo won, so nothing went")
            case .missing:
                Issue.record("round \(round): the send went missing")
            }
        }
        await runner.stop()
    }

    /// Send now twice queues nothing new: the message goes once.
    @Test func sendNowSendsOnce() async throws {
        let backend = FakeMailBackend(accountID: account.id, mailboxes: ["INBOX"])
        let (_, send) = try queueSend()
        let runner = runner(backend)
        await runner.start()
        let clock = clock
        #expect(try await eventually("waiting out the delay") { clock.hasSleeper(endingIn: Self.delay) })

        #expect(try store.sendNow(send, at: now()))
        #expect(try store.sendNow(send, at: now()))
        await runner.wake()
        try await caughtUp(runner)

        #expect(await backend.sendCalls.count == 1)
        #expect(try state(of: send) == .done)
        await runner.stop()
    }

    /// Off: the send is due at once, and goes without the clock moving.
    @Test func offSendsAtOnce() async throws {
        let backend = FakeMailBackend(accountID: account.id, mailboxes: ["INBOX"])
        _ = try queueSend(delay: 0)
        let runner = runner(backend)
        await runner.start()

        #expect(try await eventually("sent") { await backend.sent.count == 1 })
        #expect(clock.now.offset == .zero)
        await runner.stop()
    }

    /// A send cut off by an error that is neither transient nor permanent (here the server
    /// asks to sign in again; a stop mid-send is another) may have reached the server. It goes
    /// back in the queue counted as tried, so Undo can't take it back.
    @Test func sendCutOffByAnyErrorHasStarted() async throws {
        let backend = FakeMailBackend(accountID: account.id, mailboxes: ["INBOX"])
        await backend.scriptSend(.failure(.needsSignIn))
        let (_, send) = try queueSend()
        clock.advance(by: Self.delay)
        let runner = runner(backend)

        await #expect(throws: (any Error).self) { try await runner.runNext() }

        let cutOff = try #require(try store.outbox(account: account.id).first { $0.id == send })
        #expect(cutOff.state == .queued)
        #expect(cutOff.attempts >= 1)
        #expect(try store.withdrawSend(send) == .started)
    }

    /// The send falls due after the runner found nothing to claim but before it waits. It goes
    /// at once: the clock never moves and nothing wakes the runner.
    @Test func sendFallingDueBeforeTheWaitGoes() async throws {
        let backend = FakeMailBackend(accountID: account.id, mailboxes: ["INBOX"])
        _ = try queueSend()
        let readings = Readings([Self.start, Self.start.addingTimeInterval(TimeInterval(Policy.defaultSendDelay))])
        let runner = OutboxRunner(accountID: account.id, store: store, backend: backend, clock: clock, now: { readings.next() })
        await runner.start()

        #expect(try await eventually("sent") { await backend.sent.count == 1 })
        #expect(clock.now.offset == .zero)
        await runner.stop()
    }

    @Test func undoAfterTheWindowIsRefused() async throws {
        let backend = FakeMailBackend(accountID: account.id, mailboxes: ["INBOX"])
        let (_, send) = try queueSend()
        clock.advance(by: Self.delay)

        try await runner(backend).runNext()

        #expect(try store.withdrawSend(send) == .started)
        #expect(await backend.sent.count == 1)
    }

    /// RF2-3: the app quits 5 s in; the next launch sends it, once.
    @Test func quitInsideTheWindowSendsOnNextLaunchOnce() async throws {
        let backend = FakeMailBackend(accountID: account.id, mailboxes: ["INBOX"])
        _ = try queueSend()
        let first = runner(backend)
        await first.start()
        let clock = clock
        #expect(try await eventually("waiting out the delay") { clock.hasSleeper(endingIn: Self.delay) })
        clock.advance(by: .seconds(5))
        await first.stop()

        clock.advance(by: .seconds(55))
        let second = runner(backend)
        await second.start()

        #expect(try await eventually("sent") { await backend.sent.count == 1 })
        try await caughtUp(second)
        #expect(await backend.sendCalls.count == 1)
        await second.stop()
    }

    /// RF-S4: the server took the message, then the app stopped before the send was marked
    /// done. The replay doesn't fail, sends nothing more (Sent holds the Message-ID: RF-1), and
    /// the draft's files go only once the send is marked done.
    @Test func replayAfterACrashDoesNotFail() async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "fermata-crash-\(UUID())", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let database = folder.appending(path: "fermata.sqlite")
        let store = MailStore(try AppDatabase.open(at: database))
        try store.save(account)
        let file = folder.appending(path: "a.txt")
        try Data("hello".utf8).write(to: file)
        let attachment = DraftAttachment(id: UUID(), filename: "a.txt", mimeType: "text/plain", byteCount: 5, localPath: file.path)
        let (draft, send) = try queueSend(attachments: [attachment], in: store)
        let backend = FakeMailBackend(accountID: account.id, mailboxes: ["INBOX"])
        clock.advance(by: Self.delay)

        let crash = StopBeforeDone(database: database)
        try crash.arm()
        let first = runner(backend, store: store)
        await #expect(throws: (any Error).self, "stopped before markDone") { try await first.runNext() }
        try crash.lift()
        #expect(await backend.sent.count == 1, "the server has it")
        #expect(try state(of: send, in: store) == .running)
        #expect(FileManager.default.fileExists(atPath: file.path), "the files stay until the send is marked done")

        let relaunched = runner(backend, store: store)
        await relaunched.start()
        let account = account
        #expect(try await eventually("replayed") {
            let state = try store.outbox(account: account.id).first { $0.id == send }?.state
            return state != .queued && state != .running
        })
        await relaunched.stop()

        let replayed = try state(of: send, in: store)
        let calls = await backend.sendCalls.count, sent = await backend.sent.count
        #expect(replayed == .done)
        #expect(calls == 2, "the replay asked again")
        #expect(sent == 1, "Sent already held the Message-ID, so nothing went twice")
        #expect(!FileManager.default.fileExists(atPath: file.path))
        #expect(try store.draft(draft.id) == nil)
    }

    @Test func sentDraftLeavesDraftsAndTheStore() async throws {
        let backend = FakeMailBackend(accountID: account.id, mailboxes: ["INBOX"])
        let (draft, _) = try queueSend()
        clock.advance(by: Self.delay)

        try await runner(backend).runNext()

        #expect(try store.draft(draft.id) == nil)
        #expect(await backend.applied == [.deleteDraft(messageIDHeader: draft.messageIDHeader)])
    }

    @Test func missingDraftFailsWithAReason() async throws {
        let backend = FakeMailBackend(accountID: account.id, mailboxes: ["INBOX"])
        let (draft, send) = try queueSend()
        try store.deleteDraft(draft.id)
        clock.advance(by: Self.delay)

        try await runner(backend).runNext()

        #expect(try state(of: send) == .failed(reason: "This draft is no longer there."))
        #expect(await backend.sent.isEmpty)
    }

    /// Task 2.5c: once sent, the draft's copied files go too.
    @Test func sentDraftsFilesAreRemoved() async throws {
        let backend = FakeMailBackend(accountID: account.id, mailboxes: ["INBOX"])
        let folder = FileManager.default.temporaryDirectory.appending(path: "fermata-draft-\(UUID())", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let file = folder.appending(path: "a.txt")
        try Data("hello".utf8).write(to: file)
        _ = try queueSend(attachments: [DraftAttachment(id: UUID(), filename: "a.txt", mimeType: "text/plain", byteCount: 5,
                                                        localPath: file.path)])
        clock.advance(by: Self.delay)

        try await runner(backend).runNext()

        #expect(await backend.sent.count == 1)
        #expect(!FileManager.default.fileExists(atPath: file.path))
    }
}

/// A wall clock read in turns: each reading once, in order, then the last one from then on.
/// The runner's first reading is its claim, the second the wait after it.
final class Readings: Sendable {
    private let left: Mutex<[Date]>

    init(_ readings: [Date]) {
        left = Mutex(readings)
    }

    func next() -> Date {
        left.withLock { left in left.count > 1 ? left.removeFirst() : left[0] }
    }
}

/// RF-S4: the app stopping between the server taking a message and `markDone`. While armed,
/// the database refuses to mark any action done, through a trigger written over a connection of
/// its own.
struct StopBeforeDone {
    struct Refused: Error {
        let message: String
    }

    let database: URL

    func arm() throws {
        try execute("""
            CREATE TRIGGER stop_before_done BEFORE UPDATE ON outbox WHEN NEW.state = 'done'
            BEGIN SELECT RAISE(ABORT, 'stopped before markDone'); END
            """)
    }

    func lift() throws {
        try execute("DROP TRIGGER stop_before_done")
    }

    private func execute(_ sql: String) throws {
        var connection: OpaquePointer?
        defer { sqlite3_close(connection) }
        guard sqlite3_open(database.path, &connection) == SQLITE_OK, sqlite3_exec(connection, sql, nil, nil, nil) == SQLITE_OK else {
            throw Refused(message: String(cString: sqlite3_errmsg(connection)))
        }
    }
}
