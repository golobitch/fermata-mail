import FermataCore
import Foundation

/// Why an action can't be done, in words for the failure notice (task 2.2).
enum OutboxFailure: Error {
    case noArchive, noTrash, noMailbox, notSupported, draftGone, attachmentUnreadable

    static func reason(for error: any Error) -> String {
        if case .tooLarge(let limit, let service) = error as? SMTPError {
            return "This message is larger than \(service) accepts (\(limit / 1_048_576) MB)."
        }
        if case .tooLarge = error as? GmailError {
            return "This message is larger than Google accepts (25 MB)."
        }
        if case .noMailbox(let role) = error as? IMAPWriteError, let name = [Mailbox.Role.drafts: "Drafts", .sent: "Sent"][role] {
            return "This account has no \(name) mailbox."
        }
        return switch error as? OutboxFailure {
        case .noArchive: "This account has no Archive mailbox."
        case .noTrash: "This account has no Trash mailbox."
        case .noMailbox: "That mailbox is no longer on the server."
        case .draftGone: "This draft is no longer there."
        case .attachmentUnreadable: "An attachment can't be read any more."
        case .notSupported: "Fermata can't do this yet."
        case nil: "The server refused the change."
        }
    }
}

/// Replays one account's outbox through its backend (task 2.2), in queue order. Every action
/// is safe to replay, so one left running when the app quit simply runs again. It runs only
/// what it claimed in the store, so a send that Undo withdrew never goes, and one it claimed
/// can't be withdrawn (send delay, RF-S1).
actor OutboxRunner {
    let accountID: Account.ID
    private let store: MailStore
    private let backend: any MailBackend
    private let clock: any Clock<Duration>
    private let now: @Sendable () -> Date
    private let onDone: @Sendable (OutboxAction) async -> Void
    private var backoff = Backoff()
    private var loop: Task<Void, Never>?
    private var waiter: CheckedContinuation<Void, Never>?
    private var woken = false
    /// Wakes the loop when a held action falls due (undo send, task 2.4).
    private var dueTimer: Task<Void, Never>?

    init(accountID: Account.ID, store: MailStore, backend: any MailBackend, clock: any Clock<Duration>,
         now: @escaping @Sendable () -> Date = Date.init, onDone: @escaping @Sendable (OutboxAction) async -> Void = { _ in }) {
        self.accountID = accountID
        self.store = store
        self.backend = backend
        self.clock = clock
        self.now = now
        self.onDone = onDone
    }

    func start() {
        guard loop == nil else { return }
        try? store.requeueInterrupted(account: accountID)
        loop = Task { await run() }
    }

    func stop() async {
        loop?.cancel()
        dueTimer?.cancel()
        resumeWaiter()
        await loop?.value
        loop = nil
    }

    /// Something was queued: look again.
    func wake() {
        woken = true
        resumeWaiter()
    }

    /// Claims the next action that can run and runs it; `false` when there is none. A
    /// transient error puts the action back in the queue and is rethrown, so the caller waits
    /// before the next try.
    @discardableResult
    func runNext() async throws -> Bool {
        guard let action = try store.claimNext(account: accountID, now: now()) else { return false }
        let sent: Draft?
        do {
            sent = try await perform(action)
        } catch BackendError.permanent(let underlying) {
            try store.markFailed(action.id, reason: OutboxFailure.reason(for: underlying))
            return true
        } catch let failure as OutboxFailure {
            try store.markFailed(action.id, reason: OutboxFailure.reason(for: failure))
            return true
        } catch BackendError.transient where Self.isSend(action) {
            // Final review I3: a send that can't get through (SMTP blocked while IMAP works)
            // waits on its own retry time, so the actions after it still run.
            try store.retryLater(action.id, at: now().addingTimeInterval(Self.sendRetryDelay(afterAttempts: action.attempts + 1)))
            return true
        } catch {
            // A send cut off by any error may have reached the server, so it goes back counted as
            // tried, and can't be withdrawn (send delay). Other actions count transient errors.
            let transient = if case BackendError.transient = error { true } else { false }
            try store.markQueued(action.id, tried: Self.isSend(action) || transient)
            throw error
        }
        try store.markDone(action.id)
        // RF-S4: a sent draft's files go only once the send is marked done. A stop before that
        // replays the send, which still finds them (and Sent holding it, so nothing goes twice).
        if let sent { Self.removeFiles(of: sent) }
        await onDone(action)
        return true
    }

    private static func isSend(_ action: OutboxAction) -> Bool {
        if case .send = action.kind { true } else { false }
    }

    /// 30 s, doubling, at most 30 minutes.
    static func sendRetryDelay(afterAttempts attempts: Int) -> TimeInterval {
        min(30 * pow(2, Double(max(attempts - 1, 0))), 1_800)
    }

    // MARK: The loop

    private func run() async {
        while !Task.isCancelled {
            do {
                if try await runNext() {
                    backoff.reset()
                    continue
                }
                await waitForWork()
            } catch BackendError.needsSignIn {
                // RF-3: keep the queue; it runs once the person signs in again.
                try? store.setSyncStatus(.needsSignIn, for: accountID)
                return
            } catch BackendError.rateLimited(let retryAfter) {
                try? await clock.sleep(for: retryAfter)
            } catch {
                if Task.isCancelled { return }
                await pause(for: backoff.next())
            }
        }
    }

    /// Final review I3: waits out a backoff, unless new work arrives (`wake()`) first.
    private func pause(for duration: Duration) async {
        guard !woken, !Task.isCancelled else {
            woken = false
            return
        }
        let clock = self.clock
        dueTimer?.cancel()
        dueTimer = Task { [weak self] in
            guard (try? await clock.sleep(for: duration)) != nil else { return }
            await self?.wake()
        }
        await withCheckedContinuation { waiter = $0 }
        dueTimer?.cancel()
        dueTimer = nil
        woken = false
    }

    /// Until `wake()`, or until the next held action falls due. One that fell due after the
    /// claim found nothing isn't waited for: the loop claims it at once.
    private func waitForWork() async {
        guard !woken, !Task.isCancelled else {
            woken = false
            return
        }
        if let due = try? store.nextDue(account: accountID) {
            let wait = due.timeIntervalSince(now())
            guard wait > 0 else { return }
            let delay = Duration.milliseconds(Int64((wait * 1000).rounded()))
            let clock = self.clock
            dueTimer = Task { [weak self] in
                guard (try? await clock.sleep(for: delay)) != nil else { return }
                await self?.wake()
            }
        }
        await withCheckedContinuation { waiter = $0 }
        dueTimer?.cancel()
        dueTimer = nil
        woken = false
    }

    private func resumeWaiter() {
        waiter?.resume()
        waiter = nil
    }

    // MARK: Actions

    /// Returns the draft it sent, whose files go once the send is marked done.
    private func perform(_ action: OutboxAction) async throws -> Draft? {
        let mailboxes = try store.mailboxes(account: accountID)
        switch action.kind {
        case .archive(let ids):
            guard let archive = mailboxes.first(where: { $0.role == .archive }) else { throw OutboxFailure.noArchive }
            try await move(try copies(of: ids) { $0.mailbox.role == .inbox }, to: archive)
        case .delete(let ids):
            guard let trash = mailboxes.first(where: { $0.role == .trash }) else { throw OutboxFailure.noTrash }
            try await move(try copies(of: ids) { $0.mailbox.id != trash.id }, to: trash)
        case .move(let ids, let destination):
            guard let target = mailboxes.first(where: { $0.id == destination }) else { throw OutboxFailure.noMailbox }
            try await move(try copies(of: ids) { $0.mailbox.id != destination }, to: target)
        case .flag(let ids, let flagged):
            let copies = try copies(of: ids) { _ in true }
            if !copies.isEmpty { try await backend.apply(.setFlagged(flagged, copies)) }
        case .markRead(let ids, let read):
            let copies = try copies(of: ids) { _ in true }
            if !copies.isEmpty { try await backend.apply(.setSeen(read, copies)) }
        case .send(let draftID):
            guard let draft = try store.draft(draftID) else { throw OutboxFailure.draftGone }
            let message = try outgoing(draft)
            _ = try await backend.send(message)
            // Its copy in Drafts goes too; if that fails, only a stale draft is left behind.
            try? await backend.apply(.deleteDraft(messageIDHeader: draft.messageIDHeader))
            return draft
        case .saveDraft(let draftID):
            // Sent or deleted since it was queued: nothing to save.
            guard let draft = try store.draft(draftID) else { return nil }
            try await backend.apply(.saveDraft(try outgoing(draft).bytes, messageIDHeader: draft.messageIDHeader))
        case .deleteDraft(let header):
            try await backend.apply(.deleteDraft(messageIDHeader: header))
        case .snooze, .rsvp, .upsertEvent, .unsubscribe:
            throw OutboxFailure.notSupported
        }
        return nil
    }

    /// Task 2.5c: a sent draft's copied files go, and their folder once it is empty.
    static func removeFiles(of draft: Draft) {
        let files = FileManager.default
        for attachment in draft.attachments {
            let url = URL(filePath: attachment.localPath)
            try? files.removeItem(at: url)
            let folder = url.deletingLastPathComponent()
            if (try? files.contentsOfDirectory(atPath: folder.path))?.isEmpty == true { try? files.removeItem(at: folder) }
        }
    }

    /// The draft as a message from the account, under its sender name when it has one, with
    /// its files read from disk.
    private func outgoing(_ draft: Draft) throws -> OutgoingMessage {
        let account = try store.accounts().first { $0.id == accountID }
        let from = EmailAddress(name: account?.senderName, address: account?.address ?? "")
        var files: [DraftAttachment.ID: Data] = [:]
        for attachment in draft.attachments {
            guard let data = try? Data(contentsOf: URL(filePath: attachment.localPath)) else { throw OutboxFailure.attachmentUnreadable }
            files[attachment.id] = data
        }
        return OutgoingMessage(messageIDHeader: draft.messageIDHeader, from: from, recipients: draft.to + draft.cc + draft.bcc,
                               bytes: MIMEBuilder.build(draft, from: from, date: now(), attachments: files))
    }

    private func copies(of messages: [Message.ID], where include: (MessageCopy) -> Bool) throws -> [RemoteMessage.ID] {
        try messages.flatMap { try store.copies(of: $0) }.filter(include).map { RemoteMessage.ID(rawValue: $0.remoteUID) }
    }

    private func move(_ copies: [RemoteMessage.ID], to mailbox: Mailbox) async throws {
        guard !copies.isEmpty else { return }
        try await backend.apply(.move(copies, to: RemoteMailbox.ID(rawValue: mailbox.providerID)))
    }
}
