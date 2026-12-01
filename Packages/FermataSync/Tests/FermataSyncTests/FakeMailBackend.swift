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
