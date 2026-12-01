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
            await worker.start()
        }
    }

    public func stop() async {
        for worker in workers.values {
            await worker.stop()
        }
        workers.removeAll()
    }

    /// Stops one account's worker: before the account is removed, or so that `start()` runs it
    /// again after the user signs in again.
    public func stop(account: Account.ID) async {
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
