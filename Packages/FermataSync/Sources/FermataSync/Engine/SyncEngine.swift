import FermataCore
import Foundation

/// Keeps every mail account in the store current, one worker per account (task 1.6). The only
/// code that talks to providers; the app reads the store.
public actor SyncEngine {
    private let store: MailStore
    private let makeBackend: @Sendable (Account) -> (any MailBackend)?
    private let parseBody: BodyParser
    private let clock: any Clock<Duration>
    private let pollInterval: Duration
    private var workers: [Account.ID: AccountWorker] = [:]
    /// Task 2.2: each account's outbox, beside its worker.
    private var runners: [Account.ID: OutboxRunner] = [:]
    /// Task 2.7a: each running account's backend, for single parts.
    private var backends: [Account.ID: any MailBackend] = [:]

    public init(store: MailStore, backend: @escaping @Sendable (Account) -> (any MailBackend)?, parseBody: @escaping BodyParser,
                clock: any Clock<Duration> = ContinuousClock(), pollInterval: Duration = .seconds(300)) {
        self.store = store
        self.makeBackend = backend
        self.parseBody = parseBody
        self.clock = clock
        self.pollInterval = pollInterval
    }

    /// Starts a worker for each account that syncs mail and doesn't need signing in.
    /// Calling it again starts workers for accounts added since.
    public func start() async {
        for account in (try? store.accounts()) ?? [] where workers[account.id] == nil {
            guard account.syncsMail, account.syncStatus != .needsSignIn, let backend = makeBackend(account) else { continue }
            let worker = AccountWorker(
                accountID: account.id, backend: backend, store: store, parseBody: parseBody,
                clock: clock, pollInterval: pollInterval)
            workers[account.id] = worker
            backends[account.id] = backend
            await worker.start()
            // After an action the account is refreshed, so the server's new state arrives soon.
            let runner = OutboxRunner(accountID: account.id, store: store, backend: backend, clock: clock,
                                      onDone: { [worker] _ in await worker.requestPass() })
            runners[account.id] = runner
            await runner.start()
        }
    }

    public func stop() async {
        for runner in runners.values {
            await runner.stop()
        }
        runners.removeAll()
        for worker in workers.values {
            await worker.stop()
        }
        workers.removeAll()
        backends.removeAll()
    }

    /// Something was queued for the account: its runner looks again (task 2.2).
    public func outboxChanged(account: Account.ID) async {
        await runners[account]?.wake()
    }

    /// Stops one account's worker: before the account is removed, or so that `start()` runs it
    /// again after the user signs in again.
    /// Task 2.7a: the message's inline images; none when its account isn't running or the
    /// server can't be reached (the body then shows placeholders).
    public func inlineParts(of message: Message.ID) async -> [InlinePart] {
        guard let account = try? store.accountID(ofMessage: message),
            let backend = backends[account] as? any PartFetching,
            let copy = try? store.copies(of: message).first
        else { return [] }
        return (try? await backend.inlineParts(of: RemoteMessage.ID(rawValue: copy.remoteUID))) ?? []
    }

    /// Task 2.8: the attachment's file, fetched on first open into
    /// `<folder>/<account ID>/<message ID>/<attachment ID>/<safe name>` and read from there after.
    /// A folder per attachment keeps two of one name apart (final review I10).
    public func download(_ attachment: Attachment.ID, into folder: URL) async throws -> URL {
        guard let found = try store.attachment(attachment), let account = try store.accountID(ofMessage: found.messageID) else {
            throw BackendError.permanent(underlying: IMAPSessionError.noSuchMessage)
        }
        if let path = found.localPath, FileManager.default.fileExists(atPath: path) { return URL(filePath: path) }
        guard let partRef = found.partRef, let backend = backends[account] as? any PartFetching,
            let copy = try store.copies(of: found.messageID).first
        else { throw BackendError.transient(underlying: URLError(.notConnectedToInternet)) }
        let data = try await backend.attachment(partRef: partRef, of: RemoteMessage.ID(rawValue: copy.remoteUID))
        let target = folder.appending(path: account.uuidString, directoryHint: .isDirectory)
            .appending(path: found.messageID.uuidString, directoryHint: .isDirectory)
            .appending(path: found.id.uuidString, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: target, withIntermediateDirectories: true)
        let file = target.appending(path: Self.safeFileName(found.filename))
        try data.write(to: file)
        try store.setLocalPath(file.path, for: found.id)
        return file
    }

    /// A name that stays in its folder: no path, no ":", no leading dots, never empty.
    static func safeFileName(_ name: String) -> String {
        let last = name.split(whereSeparator: { $0 == "/" || $0 == ":" || $0 == "\\" }).last.map(String.init) ?? ""
        let trimmed = String(last.drop { $0 == "." }).trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? "Attachment" : trimmed
    }

    public func stop(account: Account.ID) async {
        backends.removeValue(forKey: account)
        await runners.removeValue(forKey: account)?.stop()
        await workers.removeValue(forKey: account)?.stop()
    }

    /// Runs a pass for the account now: IDLE (task 1.5) and the menu command use it.
    public func syncNow(account: Account.ID) async {
        await workers[account]?.requestPass()
    }

    /// Rebuilds the mailbox from the server in the next pass ("Resync This Mailbox"). A running
    /// worker starts the full pass itself, between fetches; without one the store is marked now.
    public func resync(mailbox: Mailbox.ID) async {
        guard let account = try? store.accountID(ofMailbox: mailbox) else { return }
        if let worker = workers[account] {
            await worker.resync(mailbox)
        } else {
            _ = try? store.beginFullPass(account: account, mailbox: mailbox)
        }
    }

    /// Downloads the message's body before any other.
    public func loadBody(of message: Message.ID) async {
        guard let account = try? store.accountID(ofMessage: message) else { return }
        await workers[account]?.prioritise(message)
    }
}
