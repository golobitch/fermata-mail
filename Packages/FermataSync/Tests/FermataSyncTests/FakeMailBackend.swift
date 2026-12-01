import FermataCore
import FermataSync
import Foundation

/// A backend whose answers a test scripts in advance (task 1.6). Each mailbox answers its
/// queued results in order; once they run out it reports no changes.
actor FakeMailBackend: MailBackend, MailPushing {
    nonisolated let accountID: Account.ID
    private nonisolated let pushes: AsyncStream<RemoteMailbox.ID>
    private nonisolated let pushContinuation: AsyncStream<RemoteMailbox.ID>.Continuation
    private var mailboxes: [RemoteMailbox]
    private var listResults: [Result<Void, BackendError>] = []
    private var scripted: [String: [Result<MailChangeSet, BackendError>]] = [:]
    private var bodies: [String: [Result<RawMessage, BackendError>]] = [:]
    private(set) var listCalls = 0
    private(set) var fetchCalls: [(mailbox: String, cursor: String?)] = []
    private(set) var bodyCalls: [String] = []

    init(accountID: Account.ID, mailboxes: [String]) {
        self.accountID = accountID
        self.mailboxes = mailboxes.map { RemoteMailbox(id: .init(rawValue: $0), name: $0, role: $0 == "INBOX" ? .inbox : nil) }
        (pushes, pushContinuation) = AsyncStream.makeStream()
    }

    nonisolated func changes() -> AsyncStream<RemoteMailbox.ID> { pushes }

    /// What IDLE would report: a change in this mailbox.
    nonisolated func push(_ mailbox: String) { pushContinuation.yield(RemoteMailbox.ID(rawValue: mailbox)) }

    /// A mailbox answered like a server: every message when asked with no cursor, nothing new otherwise.
    private var served: [String: [IncomingMessage]] = [:]
    private var holding: Set<String> = []
    private var held: [CheckedContinuation<Void, Never>] = []
    /// Fetches that waited at `hold` so far.
    private(set) var heldCount = 0

    func serve(_ mailbox: String, _ messages: [IncomingMessage]) { served[mailbox] = messages }
    /// The next fetch of `mailbox` waits until `release()`.
    func hold(_ mailbox: String) { holding.insert(mailbox) }
    func release() {
        holding.removeAll()
        let waiting = held
        held = []
        for fetch in waiting { fetch.resume() }
    }

    func scriptList(_ results: Result<Void, BackendError>...) { listResults += results }
    func script(_ mailbox: String, _ results: Result<MailChangeSet, BackendError>...) { scripted[mailbox, default: []] += results }
    func scriptBody(_ remoteUID: String, _ results: Result<RawMessage, BackendError>...) { bodies[remoteUID, default: []] += results }

    func listMailboxes() async throws -> [RemoteMailbox] {
        listCalls += 1
        if !listResults.isEmpty, case .failure(let error) = listResults.removeFirst() { throw error }
        return mailboxes
    }

    func fetchChanges(in mailbox: RemoteMailbox.ID, since cursor: SyncCursor?) async throws -> MailChangeSet {
        fetchCalls.append((mailbox.rawValue, cursor?.rawValue))
        if holding.remove(mailbox.rawValue) != nil {
            heldCount += 1
            await withCheckedContinuation { held.append($0) }
        }
        if let messages = served[mailbox.rawValue] {
            return cursor == nil
                ? MailChangeSet(upserted: messages, removedRemoteUIDs: [], cursor: SyncCursor(rawValue: "full"), hasMore: false)
                : MailChangeSet(upserted: [], removedRemoteUIDs: [], cursor: SyncCursor(rawValue: "incremental"), hasMore: false)
        }
        guard var queue = scripted[mailbox.rawValue], !queue.isEmpty else {
            return MailChangeSet(upserted: [], removedRemoteUIDs: [], cursor: cursor ?? SyncCursor(rawValue: "empty"), hasMore: false)
        }
        let next = queue.removeFirst()
        scripted[mailbox.rawValue] = queue
        return try next.get()
    }

    func fetchBody(of message: RemoteMessage.ID) async throws -> RawMessage {
        bodyCalls.append(message.rawValue)
        guard var queue = bodies[message.rawValue], !queue.isEmpty else {
            return RawMessage(bytes: Data("Body of \(message.rawValue)".utf8))
        }
        let next = queue.removeFirst()
        bodies[message.rawValue] = queue
        return try next.get()
    }
}
