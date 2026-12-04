import FermataCore
import FermataSync
import Foundation

/// A backend whose answers a test scripts in advance (task 1.6). Each mailbox answers its
/// queued results in order; once they run out it reports no changes.
actor FakeMailBackend: MailBackend, MailPushing, PartFetching {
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
    /// Fetches ("fetch <mailbox> <cursor>") and body downloads ("body <uid>") in the order they came.
    private(set) var calls: [String] = []
    /// Task 2.2: every `apply`, in order, and the copies moved so far. A copy moved again
    /// changes nothing, as on a server, so `moveEffects` counts each move once.
    private(set) var applied: [MailAction] = []
    private(set) var moveEffects = 0
    private var moved: Set<RemoteMessage.ID> = []
    private var applyResults: [Result<Void, BackendError>] = []
    /// Sent: each message once, by Message-ID.
    private(set) var sent: [OutgoingMessage] = []
    /// Every call to `send`, those the Sent check stopped included.
    private(set) var sendCalls: [OutgoingMessage] = []

    init(accountID: Account.ID, mailboxes: [String], roles: [String: Mailbox.Role] = [:]) {
        self.accountID = accountID
        self.mailboxes = mailboxes.map { RemoteMailbox(id: .init(rawValue: $0), name: $0, role: $0 == "INBOX" ? .inbox : roles[$0]) }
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
        calls.append("fetch \(mailbox.rawValue) \(cursor?.rawValue ?? "-")")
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
        calls.append("body \(message.rawValue)")
        guard var queue = bodies[message.rawValue], !queue.isEmpty else {
            return RawMessage(bytes: Data("Body of \(message.rawValue)".utf8))
        }
        let next = queue.removeFirst()
        bodies[message.rawValue] = queue
        return try next.get()
    }

    // MARK: Write half (task 2.2)

    func scriptApply(_ results: Result<Void, BackendError>...) { applyResults += results }

    /// The server did this before the app could record it (a crash mid-run).
    func preApply(_ action: MailAction) { effect(action) }

    func apply(_ action: MailAction) async throws {
        applied.append(action)
        if !applyResults.isEmpty, case .failure(let error) = applyResults.removeFirst() { throw error }
        effect(action)
    }

    private var sendResults: [Result<Void, BackendError>] = []
    func scriptSend(_ results: Result<Void, BackendError>...) { sendResults += results }

    /// Send delay: while held, a send waits on its way to the server until `releaseSends()`.
    private var holdingSends = false
    private var heldSends: [CheckedContinuation<Void, Never>] = []
    /// Sends that waited at the hold so far: the runner was inside `send`.
    private(set) var sendsHeld = 0

    func holdSends() { holdingSends = true }
    func releaseSends() {
        holdingSends = false
        let waiting = heldSends
        heldSends = []
        for send in waiting { send.resume() }
    }

    /// As the real backends do (RF-1), a message whose Message-ID Sent already holds isn't sent again.
    func send(_ message: OutgoingMessage) async throws -> RemoteMessage.ID {
        sendCalls.append(message)
        if holdingSends {
            sendsHeld += 1
            await withCheckedContinuation { heldSends.append($0) }
        }
        if !sendResults.isEmpty, case .failure(let error) = sendResults.removeFirst() { throw error }
        if let copy = sent.firstIndex(where: { $0.messageIDHeader == message.messageIDHeader }) {
            return RemoteMessage.ID(rawValue: "sent-\(copy + 1)")
        }
        sent.append(message)
        return RemoteMessage.ID(rawValue: "sent-\(sent.count)")
    }

    private func effect(_ action: MailAction) {
        guard case .move(let copies, _) = action else { return }
        for copy in copies where moved.insert(copy).inserted { moveEffects += 1 }
    }

    // MARK: Parts (tasks 2.7a, 2.8)

    private var attachmentData = Data()
    private var attachmentsByPart: [String: Data] = [:]
    private(set) var attachmentCalls: [String] = []

    func serveAttachment(_ data: Data) { attachmentData = data }
    func serveAttachment(_ data: Data, for partRef: String) { attachmentsByPart[partRef] = data }

    func inlineParts(of message: RemoteMessage.ID) async throws -> [InlinePart] { [] }

    func attachment(partRef: String, of message: RemoteMessage.ID) async throws -> Data {
        attachmentCalls.append(partRef)
        return attachmentsByPart[partRef] ?? attachmentData
    }
}
