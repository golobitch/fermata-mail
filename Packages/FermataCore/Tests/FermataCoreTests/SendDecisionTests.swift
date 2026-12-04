import Foundation
import Synchronization
import Testing
@testable import FermataCore

/// Send delay, task 3: the outbox decides, in one write each, whether the runner claimed a
/// send, Undo or Edit withdrew it, or Send now made it due (spec section 14, "Exactly once").
struct SendDecisionTests {
    static let now = MailStoreTests.now
    static let due = now.addingTimeInterval(TimeInterval(Policy.defaultSendDelay))

    let store: MailStore
    let account = MailStoreTests.account()

    init() throws {
        store = MailStore(try AppDatabase.inMemory())
        try store.save(account)
    }

    /// A saved draft.
    static func draft(_ subject: String, in store: MailStore, account: Account) throws -> Draft {
        let draft = Draft(id: UUID(), accountID: account.id, messageIDHeader: "<\(UUID())@example.test>",
                          to: [EmailAddress(name: "Ana Novak", address: "ana@example.test")], cc: [], bcc: [],
                          subject: subject, html: "", plainText: "Hi", attachments: [], inReplyTo: nil, references: [],
                          modifiedAt: now)
        try store.save(draft)
        return draft
    }

    func draft(_ subject: String = "Hello") throws -> Draft {
        try Self.draft(subject, in: store, account: account)
    }

    /// The person's send of `draft`, due `delay` seconds after `now`.
    func send(_ draft: Draft, delay: Int = Policy.defaultSendDelay, at now: Date = Self.now) throws -> OutboxAction.ID {
        try #require(try store.enqueueSend(draftID: draft.id, account: account.id, origin: .user, needsApproval: false,
                                           at: now, delay: delay))
    }

    func stored(_ id: OutboxAction.ID) throws -> OutboxAction? {
        try store.outbox(account: account.id).first { $0.id == id }
    }

    func claim(at now: Date = Self.due) throws -> OutboxAction? {
        try store.claimNext(account: account.id, now: now)
    }

    @Test func withdrawBeforeClaimWins() throws {
        let draft = try draft()
        let id = try send(draft)

        #expect(try store.withdrawSend(id) == .withdrawn(draftID: draft.id))
        #expect(try claim() == nil)
        #expect(try stored(id) == nil)
        #expect(try store.draft(draft.id) == draft, "the draft stays, to edit or send again")
    }

    @Test func claimBeforeWithdrawWins() throws {
        let id = try send(try draft())

        let claimed = try #require(try claim())
        #expect(claimed.id == id)
        #expect(claimed.state == .running)
        #expect(try store.withdrawSend(id) == .started)
        #expect(try stored(id)?.state == .running)
    }

    /// A try that ended in a transient error may have reached the server (plan call 1).
    @Test func triedSendHasStarted() throws {
        let id = try send(try draft())
        _ = try claim()
        try store.retryLater(id, at: Self.due.addingTimeInterval(30))
        #expect(try stored(id)?.state == .queued)
        #expect(try stored(id)?.attempts == 1)

        #expect(try store.withdrawSend(id) == .started)
        #expect(try !store.sendNow(id, at: Self.due))
        #expect(try stored(id)?.notBefore == Self.due.addingTimeInterval(30))
    }

    /// A claim the app stopped in the middle of counts as a try: the send may have reached the
    /// server, so once the relaunch puts it back in the queue it can't be withdrawn or hurried.
    @Test func interruptedClaimHasStarted() throws {
        let id = try send(try draft())
        _ = try claim()
        try store.requeueInterrupted(account: account.id)

        #expect(try stored(id)?.state == .queued)
        #expect(try stored(id)?.attempts == 1)
        #expect(try store.withdrawSend(id) == .started)
        #expect(try !store.sendNow(id, at: Self.due))
    }

    /// Owner's answer 4: Edit on a send that has been tried takes the retry back while the
    /// runner isn't sending it, whatever its tries. Only Edit on a tried send uses it.
    @Test func withdrawRetryWhileQueued() throws {
        let draft = try draft()
        let id = try send(draft)
        _ = try claim()
        for attempt in 1...3 {
            try store.retryLater(id, at: Self.due.addingTimeInterval(TimeInterval(30 * attempt)))
            if attempt < 3 { _ = try claim(at: Self.due.addingTimeInterval(TimeInterval(30 * attempt))) }
        }
        #expect(try stored(id)?.attempts == 3)
        #expect(try store.withdrawSend(id) == .started, "Undo still can't take it back")

        #expect(try store.withdrawRetry(id) == .withdrawn(draftID: draft.id))
        #expect(try stored(id) == nil)
        #expect(try store.draft(draft.id) == draft, "the draft stays, to edit")
        #expect(try store.withdrawRetry(id) == .missing)
    }

    @Test func withdrawRetryLosesToTheRunner() throws {
        let id = try send(try draft())
        _ = try claim()
        try store.retryLater(id, at: Self.due.addingTimeInterval(30))
        let retry = try #require(try claim(at: Self.due.addingTimeInterval(30)))
        #expect(retry.state == .running)

        #expect(try store.withdrawRetry(id) == .started, "running")
        #expect(try stored(id)?.state == .running)
        try store.markDone(id)
        #expect(try store.withdrawRetry(id) == .started, "done")
        #expect(try stored(id)?.state == .done)
    }

    /// Only sends: any other action is no send to withdraw.
    @Test func withdrawRetryOnlyTakesSends() throws {
        let archive = OutboxAction(id: UUID(), accountID: account.id, kind: .archive(messageIDs: [UUID()]), origin: .user,
                                   needsApproval: false, approvedAt: nil, state: .queued, createdAt: Self.now, modifiedAt: Self.now)
        try store.enqueue(archive)

        #expect(try store.withdrawRetry(archive.id) == .missing)
        #expect(try stored(archive.id) != nil)
    }

    @Test func withdrawTwice() throws {
        let draft = try draft()
        let id = try send(draft)

        #expect(try store.withdrawSend(id) == .withdrawn(draftID: draft.id))
        #expect(try store.withdrawSend(id) == .missing)
        #expect(try !store.sendNow(id, at: Self.now))
    }

    @Test func sendNowMovesTheTime() throws {
        let id = try send(try draft())
        let pressed = Self.now.addingTimeInterval(3)

        #expect(try store.sendNow(id, at: pressed))
        #expect(try stored(id)?.notBefore == pressed)
        #expect(try store.sendNow(id, at: pressed.addingTimeInterval(1)), "pressed again: still due, nothing new queued")
        #expect(try store.outbox(account: account.id).map(\.id) == [id])
        #expect(try claim(at: pressed)?.id == id)

        let claimed = try stored(id)
        #expect(try !store.sendNow(id, at: pressed.addingTimeInterval(2)))
        #expect(try stored(id) == claimed, "a claimed send is left as it is")
    }

    /// Plan call 2: Send after Edit works only because Edit withdrew the first send.
    @Test func oneLiveSendPerDraft() throws {
        let draft = try draft()
        let first = try send(draft)
        func again() throws -> OutboxAction.ID? {
            try store.enqueueSend(draftID: draft.id, account: account.id, origin: .user, needsApproval: false,
                                  at: Self.now, delay: Policy.defaultSendDelay)
        }

        #expect(try again() == nil, "while the first is queued")
        #expect(try store.withdrawSend(first) == .withdrawn(draftID: draft.id))
        let second = try #require(try again(), "after a withdrawal")
        #expect(try claim()?.id == second)
        #expect(try again() == nil, "while the second is running")
        #expect(try store.outbox(account: account.id).map(\.id) == [second])
    }

    @Test func offIsDueAtOnce() throws {
        let id = try send(try draft(), delay: 0)

        #expect(try stored(id)?.notBefore == Self.now)
        #expect(try claim(at: Self.now)?.id == id)
    }

    /// Plan call 13: an approved send waits the delay set at the moment it is approved.
    @Test func approvalHoldsTheSend() throws {
        let agent = OutboxAction.Origin.agent(clientID: UUID())
        let draft = try draft()
        let send = try #require(try store.enqueueSend(draftID: draft.id, account: account.id, origin: agent, needsApproval: true,
                                                      at: Self.now, delay: 0))
        let archive = OutboxAction(id: UUID(), accountID: account.id, kind: .archive(messageIDs: [UUID()]), origin: agent,
                                   needsApproval: true, approvedAt: nil, state: .queued, createdAt: Self.now, modifiedAt: Self.now)
        try store.enqueue(archive)
        #expect(try claim(at: Self.now) == nil, "nothing runs before approval")
        let approval = Self.now.addingTimeInterval(600)

        try store.approve(send, at: approval, sendDelay: 30)
        try store.approve(archive.id, at: approval, sendDelay: 30)

        #expect(try stored(send)?.approvedAt == approval)
        #expect(try stored(send)?.notBefore == approval.addingTimeInterval(30))
        #expect(try stored(archive.id)?.approvedAt == approval)
        #expect(try stored(archive.id)?.notBefore == nil)
        #expect(try claim(at: approval)?.id == archive.id, "the send waits its 30 s")
        #expect(try claim(at: approval.addingTimeInterval(30))?.id == send)
    }

    @Test func snapshotListsWaitingSends() throws {
        let agent = OutboxAction.Origin.agent(clientID: UUID())
        let going = try draft("Going")
        let goingID = try send(going, delay: 0)
        _ = try claim(at: Self.now)
        let done = try send(try draft("Done"), delay: 0)
        _ = try claim(at: Self.now)
        try store.markDone(done)
        let failed = try send(try draft("Failed"), delay: 0)
        _ = try claim(at: Self.now)
        try store.markFailed(failed, reason: "The server refused the change.")
        let late = try draft("Late"), early = try draft("Early"), alsoEarly = try draft("Also early")
        let lateID = try send(late, delay: 60)
        let earlyID = try send(early, delay: 10)
        let alsoEarlyID = try send(alsoEarly, delay: 10)
        let approved = try draft("Approved")
        let approvedID = try #require(try store.enqueueSend(draftID: approved.id, account: account.id, origin: agent,
                                                            needsApproval: true, at: Self.now, delay: 0))
        try store.approve(approvedID, at: Self.now, sendDelay: 30)
        let unapproved = try draft("Unapproved")
        _ = try store.enqueueSend(draftID: unapproved.id, account: account.id, origin: agent, needsApproval: true, at: Self.now, delay: 0)

        let snapshot = try store.snapshot()

        #expect(snapshot.waitingSends.map(\.action.id) == [goingID, earlyID, alsoEarlyID, approvedID, lateID],
                "by due time, then queue order")
        #expect(snapshot.waitingSends.map(\.draft) == [going, early, alsoEarly, approved, late])
        #expect(snapshot.waitingSends.first?.action.state == .running)
        #expect(snapshot.failedActions.map(\.id) == [failed])
    }

    /// RF-S1: the runner's claim and Undo, started together on a pool (one writer, many
    /// readers), as in the app. Each round exactly one wins.
    @Test func claimAndWithdrawRace() async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "fermata-race-\(UUID())", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = MailStore(try AppDatabase.open(at: folder.appending(path: "fermata.sqlite")))
        let account = account
        try store.save(account)

        for round in 0..<200 {
            let draft = try Self.draft("Round \(round)", in: store, account: account)
            let id = try #require(try store.enqueueSend(draftID: draft.id, account: account.id, origin: .user,
                                                        needsApproval: false, at: Self.now, delay: 0))

            let (claim, answer) = try await Self.together(round.isMultiple(of: 2)) {
                try store.claimNext(account: account.id, now: Self.now)
            } and: {
                try store.withdrawSend(id)
            }

            let row = try store.outbox(account: account.id).first { $0.id == id }
            switch answer {
            case .started:
                #expect(claim?.id == id, "round \(round): Undo lost, so the runner has it")
                #expect(row?.state == .running, "round \(round)")
                try store.markDone(id)
            case .withdrawn(let draftID):
                #expect(draftID == draft.id, "round \(round)")
                #expect(claim == nil, "round \(round): Undo won, so the runner has nothing")
                #expect(row == nil, "round \(round)")
            case .missing:
                Issue.record("round \(round): the send went missing")
            }
        }
    }

    /// Runs `one` and `other` on two tasks that wait for each other at a start line, then go
    /// at once. The task made first tends to get there first, so `oneFirst` alternates it.
    static func together<A: Sendable, B: Sendable>(
        _ oneFirst: Bool, _ one: @escaping @Sendable () throws -> A, and other: @escaping @Sendable () throws -> B
    ) async throws -> (A, B) {
        let line = StartLine(runners: 2)
        let first = { @Sendable in await line.arrive() }
        if oneFirst {
            let a = Task { await first(); return try one() }
            let b = Task { await first(); return try other() }
            return (try await a.value, try await b.value)
        }
        let b = Task { await first(); return try other() }
        let a = Task { await first(); return try one() }
        return (try await a.value, try await b.value)
    }
}

/// Holds each task that arrives until all of them have, then lets them all go.
final class StartLine: Sendable {
    private let runners: Int
    private let waiting = Mutex<[CheckedContinuation<Void, Never>]>([])

    init(runners: Int) {
        self.runners = runners
    }

    func arrive() async {
        await withCheckedContinuation { continuation in
            let everyone = waiting.withLock { waiting -> [CheckedContinuation<Void, Never>] in
                waiting.append(continuation)
                guard waiting.count == runners else { return [] }
                defer { waiting = [] }
                return waiting
            }
            for runner in everyone { runner.resume() }
        }
    }
}
