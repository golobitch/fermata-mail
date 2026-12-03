import Foundation
import Testing
@testable import FermataCore

/// Task 2.1: the outbox keeps queued actions, in order, across a relaunch.
struct OutboxStoreTests {
    static let now = MailStoreTests.now
    static let refused = "The server refused the change."

    let folder: URL
    let url: URL
    let store: MailStore
    let account = MailStoreTests.account()

    init() throws {
        folder = FileManager.default.temporaryDirectory.appending(path: "fermata-outbox-\(UUID())", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        url = folder.appending(path: "fermata.sqlite")
        store = MailStore(try AppDatabase.open(at: url))
        try store.save(account)
    }

    func action(_ kind: OutboxAction.Kind = .archive(messageIDs: [UUID()]), origin: OutboxAction.Origin = .user,
                needsApproval: Bool = false, notBefore: Date? = nil) -> OutboxAction {
        OutboxAction(id: UUID(), accountID: account.id, kind: kind, origin: origin, needsApproval: needsApproval,
                     approvedAt: nil, state: .queued, createdAt: Self.now, modifiedAt: Self.now, notBefore: notBefore)
    }

    @Test func enqueuedActionsReloadInOrder() throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let actions = [
            action(.archive(messageIDs: [UUID()])),
            action(.flag(messageIDs: [UUID(), UUID()], isFlagged: true), origin: .agent(clientID: UUID()), needsApproval: true),
            action(.send(draftID: UUID()), notBefore: Self.now.addingTimeInterval(10)),
        ]
        for action in actions { try store.enqueue(action) }

        let reopened = MailStore(try AppDatabase.open(at: url))

        #expect(try reopened.outbox(account: account.id) == actions)
    }

    @Test func claimNextSkipsWhatCannotRunYet() throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let waiting = action(origin: .agent(clientID: UUID()), needsApproval: true)
        let later = action(notBefore: Self.now.addingTimeInterval(60))
        let failed = action()
        let ready = action()
        for action in [waiting, later, failed, ready] { try store.enqueue(action) }
        try store.markFailed(failed.id, reason: Self.refused)

        #expect(try store.claimNext(account: account.id, now: Self.now)?.id == ready.id)
        #expect(try store.claimNext(account: account.id, now: Self.now) == nil, "claimed already")
        try store.approve(waiting.id, at: Self.now, sendDelay: Policy.defaultSendDelay)
        #expect(try store.claimNext(account: account.id, now: Self.now)?.id == waiting.id)
        #expect(try store.claimNext(account: account.id, now: Self.now.addingTimeInterval(60))?.id == later.id)
    }

    @Test func cancelWorksOnlyWhileQueued() throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let queued = action(), running = action(), done = action()
        for action in [queued, running, done] { try store.enqueue(action) }
        try store.markRunning(running.id)
        try store.markDone(done.id)

        #expect(try store.cancel(queued.id))
        #expect(try !store.cancel(running.id))
        #expect(try !store.cancel(done.id))
        #expect(try store.outbox(account: account.id).map(\.state) == [.running, .done])
    }

    @Test func interruptedActionsAreQueuedAgain() throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let interrupted = action()
        try store.enqueue(interrupted)
        try store.markRunning(interrupted.id)

        try store.requeueInterrupted(account: account.id)

        #expect(try store.outbox(account: account.id).first?.state == .queued)
        #expect(try store.outbox(account: account.id).first?.attempts == 1, "an interrupted run counts as a try")
    }

    @Test func failuresKeepTheirReasonAndAttemptsAreCounted() throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let tried = action()
        try store.enqueue(tried)
        try store.recordAttempt(tried.id)
        try store.recordAttempt(tried.id)
        try store.markFailed(tried.id, reason: Self.refused)

        let stored = try #require(try store.outbox(account: account.id).first)
        #expect(stored.attempts == 2)
        #expect(stored.state == .failed(reason: Self.refused))
    }

    @Test func awaitingApprovalNeedsApprovalAndNoApproval() {
        var queued = action(origin: .agent(clientID: UUID()), needsApproval: true)
        #expect(queued.isAwaitingApproval)
        queued.approvedAt = Self.now
        #expect(!queued.isAwaitingApproval)
        #expect(!action().isAwaitingApproval)
    }

    @Test func outboxIsFermataOnlyState() {
        #expect(AppDatabase.fermataOnlyTables.contains("outbox"))
    }
}
