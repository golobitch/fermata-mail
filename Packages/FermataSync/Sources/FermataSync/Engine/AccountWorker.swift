import FermataCore
import Foundation

/// Keeps one account current (task 1.6). A pass lists the mailboxes, brings each one up to
/// date in batches, removes messages no mailbox holds any more, then downloads bodies newest
/// first. Passes run on start, every `pollInterval`, and when asked; a body asked for jumps the
/// queue between batches, and between the pages of a pass.
actor AccountWorker {
    static let bodyBatch = 25
    static let failedPassesBeforeShowing = 3

    let accountID: Account.ID
    private let backend: any MailBackend
    private let store: MailStore
    private let parseBody: BodyParser
    private let clock: any Clock<Duration>
    private let pollInterval: Duration

    private var loop: Task<Void, Never>?
    private var pushListener: Task<Void, Never>?
    private var pollTimer: Task<Void, Never>?
    private var passRequested = false
    private var wake: CheckedContinuation<Void, Never>?
    private var priority: [Message.ID] = []
    /// Mailboxes to rebuild at the start of their next sync ("Resync This Mailbox").
    private var resyncRequested: Set<Mailbox.ID> = []
    /// Bodies that failed for good this launch; tried again after a restart.
    /// Remote copies whose body failed for good. Keyed by copy, not message: a message moved
    /// on another device is fetched again from its new mailbox.
    private var skipped: Set<String> = []
    private var backoff = Backoff()
    /// Header passes that failed in a row (task 2.0a).
    private var failedPasses = 0

    init(accountID: Account.ID, backend: any MailBackend, store: MailStore, parseBody: @escaping BodyParser,
         clock: any Clock<Duration>, pollInterval: Duration) {
        self.accountID = accountID
        self.backend = backend
        self.store = store
        self.parseBody = parseBody
        self.clock = clock
        // Task 3.3a: a backend that names its interval (Gmail) is polled at it.
        self.pollInterval = (backend as? any MailPolling)?.pollInterval ?? pollInterval
    }

    func start() {
        guard loop == nil else { return }
        passRequested = true
        loop = Task { await run() }
        // A backend that hears changes as they happen (IMAP IDLE) runs a pass for each.
        if let pushing = backend as? any MailPushing {
            pushListener = Task { [weak self] in
                for await _ in pushing.changes() {
                    await self?.requestPass()
                }
            }
        }
    }

    func stop() async {
        loop?.cancel()
        pollTimer?.cancel()
        pushListener?.cancel()
        wake?.resume()
        wake = nil
        await loop?.value
        loop = nil
    }

    /// Runs a pass as soon as the current step ends.
    func requestPass() {
        passRequested = true
        wakeUp()
    }

    /// Rebuilds the mailbox in the next pass. The full pass starts when that pass reaches the
    /// mailbox, so a fetch already under way can't write an incremental cursor over it.
    func resync(_ mailbox: Mailbox.ID) {
        resyncRequested.insert(mailbox)
        requestPass()
    }

    /// Downloads this message's body before the others.
    func prioritise(_ message: Message.ID) {
        priority.removeAll { $0 == message }
        priority.insert(message, at: 0)
        wakeUp()
    }

    /// One header pass and the body downloads after it. Throws what the backend throws, except
    /// `cursorInvalid` (a full pass follows) and a mailbox's or body's `permanent` (that one is
    /// skipped).
    func runPass() async throws {
        do {
            try await syncHeaders()
        } catch {
            recordFailedPass(error)
            throw error
        }
        failedPasses = 0
        try await downloadBodies()
    }

    private func syncHeaders() async throws {
        let remote = try await backend.listMailboxes()
        let mailboxes = try store.saveMailboxes(
            remote.map { Mailbox(id: UUID(), accountID: accountID, name: $0.name, role: $0.role, providerID: $0.id.rawValue, unreadCount: 0) },
            for: accountID)
        var failure: String?
        for mailbox in mailboxes {
            do {
                try await sync(mailbox)
            } catch BackendError.permanent(let underlying) {
                failure = failure ?? SyncFailure.reason(for: BackendError.permanent(underlying: underlying), mailbox: mailbox.name)
            }
        }
        // Only after every mailbox was seen: a message moved to a mailbox that failed must not vanish.
        if failure == nil {
            try store.removeOrphanedMessages(account: accountID)
        }
        try store.setSyncStatus(failure.map { .failing(reason: $0) } ?? .ok, for: accountID, syncedAt: failure == nil ? Date() : nil)
    }

    /// Task 2.0a: a failure the person should know about reaches the account row. A refusal or an
    /// untrusted server shows at once; a lost connection after `failedPassesBeforeShowing` passes
    /// in a row. The loop keeps retrying either way, and the next clean pass clears it.
    private func recordFailedPass(_ error: any Error) {
        guard !Task.isCancelled, !(error is CancellationError) else { return }
        switch error {
        case BackendError.needsSignIn, BackendError.rateLimited: return
        case BackendError.permanent: failedPasses = Self.failedPassesBeforeShowing
        default: failedPasses += 1
        }
        guard failedPasses >= Self.failedPassesBeforeShowing else { return }
        try? store.setSyncStatus(.failing(reason: SyncFailure.reason(for: error, mailbox: nil)), for: accountID)
    }

    // MARK: The loop

    private func run() async {
        while !Task.isCancelled {
            do {
                if passRequested {
                    passRequested = false
                    restartPollTimer()
                    try await runPass()
                    backoff.reset()
                } else {
                    try await downloadBodies()
                }
                await waitForWork()
            } catch BackendError.needsSignIn {
                // RF-3: keep the data, stop syncing until the user signs in again.
                try? store.setSyncStatus(.needsSignIn, for: accountID)
                pollTimer?.cancel()
                return
            } catch BackendError.rateLimited(let retryAfter) {
                try? await clock.sleep(for: retryAfter)
                passRequested = true
            } catch {
                if Task.isCancelled { return }
                try? await clock.sleep(for: backoff.next())
                passRequested = true
            }
        }
    }

    private func restartPollTimer() {
        pollTimer?.cancel()
        let clock = self.clock
        let interval = pollInterval
        pollTimer = Task { [weak self] in
            guard (try? await clock.sleep(for: interval)) != nil else { return }
            await self?.requestPass()
        }
    }

    private func waitForWork() async {
        guard !passRequested, priority.isEmpty, !Task.isCancelled else { return }
        await withCheckedContinuation { wake = $0 }
    }

    private func wakeUp() {
        wake?.resume()
        wake = nil
    }

    // MARK: Mailboxes

    private func sync(_ mailbox: Mailbox) async throws {
        var position = try store.syncPosition(account: accountID, mailbox: mailbox.id)
        if resyncRequested.remove(mailbox.id) != nil {
            position = SyncPosition(cursor: nil, fullPassGeneration: try store.beginFullPass(account: accountID, mailbox: mailbox.id))
        } else if position.cursor == nil && position.fullPassGeneration == nil {
            position.fullPassGeneration = try store.beginFullPass(account: accountID, mailbox: mailbox.id)
        }
        var resets = 0
        while true {
            try Task.checkCancellation()
            let changes: MailChangeSet
            do {
                changes = try await backend.fetchChanges(
                    in: RemoteMailbox.ID(rawValue: mailbox.providerID), since: position.cursor.map(SyncCursor.init(rawValue:)))
            } catch BackendError.cursorInvalid {
                // RF-2: rebuild the mailbox; a second reset in one pass is not progress.
                resets += 1
                guard resets == 1 else { throw BackendError.permanent(underlying: BackendError.cursorInvalid) }
                position = SyncPosition(cursor: nil, fullPassGeneration: try store.beginFullPass(account: accountID, mailbox: mailbox.id))
                continue
            }
            try store.apply(MailboxChanges(
                accountID: accountID, mailboxID: mailbox.id, upserted: changes.upserted,
                removedRemoteUIDs: changes.removedRemoteUIDs, flagChanges: changes.flagChanges, cursor: changes.cursor.rawValue,
                resyncGeneration: position.fullPassGeneration,
                finishesResync: position.fullPassGeneration != nil && !changes.hasMore))
            position.cursor = changes.cursor.rawValue
            guard changes.hasMore else { return }
            // Phase 3 final review I1: a long pass (a first sync, or a rebuild after a reset)
            // serves the bodies asked for between its pages, not after the last one.
            try await downloadRequestedBodies()
        }
    }

    // MARK: Bodies

    /// Downloads bodies in batches until none are left, or until a pass is due.
    private func downloadBodies() async throws {
        while !passRequested {
            let batch = try nextBodyBatch()
            guard !batch.isEmpty else { return }
            for request in batch {
                try Task.checkCancellation()
                try await download(request)
            }
        }
    }

    /// Only the bodies asked for (an opened message goes first: spec section 5), between the
    /// pages of a pass. One that fails for now stays first in line, and the pass goes on: a
    /// body doesn't fail the header pass.
    private func downloadRequestedBodies() async throws {
        while !priority.isEmpty {
            try Task.checkCancellation()
            let message = priority.removeFirst()
            guard let request = try store.bodyRequest(for: message) else { continue }
            do {
                try await download(request)
            } catch where !(error is CancellationError) {
                if !priority.contains(message) { priority.insert(message, at: 0) }
                return
            }
        }
    }

    /// Fetches, parses and stores one body. One that fails for good is skipped from then on.
    private func download(_ request: BodyRequest) async throws {
        do {
            let raw = try await backend.fetchBody(of: RemoteMessage.ID(rawValue: request.remoteUID))
            let parsed = parseBody(raw)
            try store.saveBody(
                MessageBody(id: UUID(), messageID: request.messageID, plainText: parsed.plainText, sanitizedHTML: parsed.sanitizedHTML),
                attachments: parsed.attachments.map {
                    Attachment(id: UUID(), messageID: request.messageID, filename: $0.filename, mimeType: $0.mimeType,
                               byteCount: $0.byteCount, localPath: nil, partRef: $0.partRef)
                },
                snippet: parsed.snippet.isEmpty ? nil : parsed.snippet)
        } catch BackendError.permanent {
            skipped.insert(request.remoteUID)
        }
    }

    /// Asked-for bodies first, then the newest without one.
    private func nextBodyBatch() throws -> [BodyRequest] {
        var batch: [BodyRequest] = []
        while batch.count < Self.bodyBatch, !priority.isEmpty {
            let message = priority.removeFirst()
            if let request = try store.bodyRequest(for: message) { batch.append(request) }
        }
        if batch.count < Self.bodyBatch {
            let chosen = Set(batch.map(\.messageID))
            let queued = try store.bodyQueue(account: accountID, limit: Self.bodyBatch + skipped.count + batch.count)
                .filter { !skipped.contains($0.remoteUID) && !chosen.contains($0.messageID) }
            batch += queued.prefix(Self.bodyBatch - batch.count)
        }
        return batch
    }
}
