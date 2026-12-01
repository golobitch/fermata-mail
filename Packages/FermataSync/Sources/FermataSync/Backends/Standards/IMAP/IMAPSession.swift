import Foundation
import Network
import NIOConcurrencyHelpers
import NIOCore
import NIOIMAP

/// Why an IMAP session stopped or a command failed. `IMAPErrors` maps these to `BackendError`.
enum IMAPSessionError: Error, Equatable {
    /// The server sent BYE (as `.fatal` or, during IDLE in 0.5.0, as an untagged `bye`).
    case serverClosed(String)
    /// The connection went away without a BYE.
    case connectionClosed
    /// No response within the time allowed: the connection is presumed dead.
    case timeout
    /// A tagged NO or BAD, with its response code (such as "AUTHENTICATIONFAILED") and text.
    case commandFailed(code: String?, text: String)
    /// Something the session couldn't read, such as a parse error.
    case unexpected(String)
    /// The server returned nothing for the UID: the message was moved or deleted.
    case noSuchMessage
    /// TLS refused the connection (task 2.0a).
    case secureConnection(SecureConnectionError)
}

/// One IMAP connection (task 1.5; from the task 1.3 spike, candidate A). swift-nio-imap parses
/// and frames; this session tags commands, sends one at a time, collects untagged responses
/// until the tagged one, and runs IDLE with a deadline. Timeouts run on the injected clock.
actor IMAPSession {
    /// Room for a BODYSTRUCTURE with hundreds of parts; the 8 KiB default fails (issue #895).
    static let maximumLineSize = 1 << 20
    static let responseTimeout: Duration = .seconds(60)

    private let channel: any Channel
    private let responses: ResponseQueue
    private let clock: any Clock<Duration>
    private var nextTag = 1
    private(set) var capabilities: Set<String> = []
    private(set) var selected: String?

    private init(channel: any Channel, responses: ResponseQueue, clock: any Clock<Duration>) {
        self.channel = channel
        self.responses = responses
        self.clock = clock
    }

    /// Puts the IMAP handlers on `channel`; the server's greeting is read by `waitForGreeting`.
    static func prepare(on channel: any Channel, clock: any Clock<Duration>) async throws -> IMAPSession {
        let responses = ResponseQueue(clock: clock)
        try await channel.eventLoop.submit {
            try addHandlers(to: channel.pipeline.syncOperations, responses: responses)
        }.get()
        return IMAPSession(channel: channel, responses: responses, clock: clock)
    }

    /// For a channel whose handlers went on in its initializer, before any byte could arrive.
    static func attach(to channel: any Channel, responses: ResponseQueue, clock: any Clock<Duration>) -> IMAPSession {
        IMAPSession(channel: channel, responses: responses, clock: clock)
    }

    static func addHandlers(to pipeline: ChannelPipeline.SynchronousOperations, responses: ResponseQueue) throws {
        try pipeline.addHandler(IMAPClientHandler(maximumBufferSize: maximumLineSize))
        try pipeline.addHandler(ResponseForwarder(responses))
    }

    func waitForGreeting() async throws {
        switch try await responses.next(timeout: Self.responseTimeout) {
        case .untagged(.conditionalState(.ok(let text))), .untagged(.conditionalState(.preauth(let text))):
            capabilities.formUnion(Self.capabilities(in: text))
        case .fatal(let text), .untagged(.conditionalState(.bye(let text))):
            throw IMAPSessionError.serverClosed(text.text)
        case let other:
            throw IMAPSessionError.unexpected("greeting: \(other)")
        }
    }

    func close() async {
        try? await channel.close()
    }

    // MARK: Commands

    @discardableResult
    func refreshCapabilities() async throws -> Set<String> {
        let found = try await run(.capability).flatMap { response -> [String] in
            if case .untagged(.capabilityData(let list)) = response { return list.map(Self.name) }
            return []
        }
        capabilities = Set(found)
        return capabilities
    }

    /// AUTHENTICATE PLAIN with the initial response (SASL-IR). The password goes only into the
    /// command; no error carries it.
    func authenticatePlain(user: String, password: String) async throws {
        var credentials = ByteBuffer()
        credentials.writeBytes([0] + Array(user.utf8) + [0] + Array(password.utf8))
        let responses = try await run(.authenticate(mechanism: .plain, initialResponse: InitialResponse(credentials)))
        capabilities.formUnion(responses.flatMap { response -> [String] in
            if case .untagged(.capabilityData(let list)) = response { return list.map(Self.name) }
            return []
        })
    }

    /// ENABLE QRESYNC. iCloud answers OK without an untagged ENABLED; the caller treats QRESYNC
    /// as on whenever it is advertised.
    func enableQResync() async throws {
        _ = try await run(.enable([.qresync]))
    }

    struct ListedMailbox: Sendable, Equatable {
        /// The name as the server sent it (modified UTF-7), for SELECT.
        var rawName: String
        /// Decoded for people.
        var displayName: String
        /// Lower-cased, such as "\\noselect" or "\\sent".
        var attributes: Set<String>
    }

    func list() async throws -> [ListedMailbox] {
        let responses = try await run(.list(nil, reference: MailboxName(ByteBuffer()), .mailbox(ByteBuffer(string: "*"))))
        return responses.compactMap { response -> ListedMailbox? in
            guard case .untagged(.mailboxData(.list(let info))) = response else { return nil }
            let components = info.path.displayStringComponents()
            return ListedMailbox(
                rawName: String(decoding: info.path.name.bytes, as: UTF8.self),
                displayName: components.joined(separator: "/"),
                attributes: Set(info.attributes.map { String($0).lowercased() }))
        }
    }

    struct SelectedMailbox: Sendable, Equatable {
        var uidValidity: UInt32
        var uidNext: UInt32
        var highestModSeq: UInt64?
        var exists: Int
    }

    /// SELECT with CONDSTORE. Skipped when the mailbox is already selected and `force` is false.
    @discardableResult
    func select(_ rawName: String, force: Bool = true) async throws -> SelectedMailbox? {
        if !force, selected == rawName { return nil }
        let name = rawName.uppercased() == "INBOX" ? MailboxName.inbox : MailboxName(ByteBuffer(string: rawName))
        selected = nil
        var status = SelectedMailbox(uidValidity: 0, uidNext: 0, highestModSeq: nil, exists: 0)
        for response in try await run(.select(name, [.condStore])) {
            switch response {
            case .untagged(.mailboxData(.exists(let count))):
                status.exists = count
            case .untagged(.conditionalState(.ok(let text))):
                switch text.code {
                case .uidValidity(let value): status.uidValidity = UInt32(value)
                case .uidNext(let value): status.uidNext = UInt32(value)
                case .highestModificationSequence(let value): status.highestModSeq = UInt64(value)
                default: break
                }
            default:
                break
            }
        }
        selected = rawName
        return status
    }

    /// Every UID at or above `from` in the selected mailbox, through ESEARCH when offered.
    func uids(from: UInt32 = 1) async throws -> [UInt32] {
        let range = MessageIdentifierSet<UID>(UID(exactly: max(from, 1))!...UID.max)
        let key = SearchKey.uid(.set(MessageIdentifierSetNonEmpty(set: range)!))
        let extended = capabilities.contains("ESEARCH")
        let responses = try await run(.uidSearch(key: key, returnOptions: extended ? [.all] : []))
        var found: [UInt32] = []
        for response in responses {
            switch response {
            case .untagged(.mailboxData(.extendedSearch(let result))):
                for case .all(.set(let set)) in result.returnData {
                    for range in set.set.ranges {
                        found.append(contentsOf: (range.lowerBound.rawValue...range.upperBound.rawValue).map { $0 })
                    }
                }
            case .untagged(.mailboxData(.search(let identifiers, _))):
                found.append(contentsOf: identifiers.map(\.rawValue))
            default:
                break
            }
        }
        // "n:*" always matches the last message, even below n.
        return found.filter { $0 >= from }
    }

    struct HeaderFetch: Sendable {
        var uid: UInt32
        var flags: Set<String>
        var modSeq: UInt64?
        var internalDate: Date?
        var size: Int?
        var header: Data
    }

    static let headerFields = [
        "FROM", "TO", "CC", "SUBJECT", "DATE", "MESSAGE-ID", "IN-REPLY-TO", "REFERENCES",
        "LIST-ID", "LIST-UNSUBSCRIBE", "LIST-UNSUBSCRIBE-POST", "AUTHENTICATION-RESULTS",
    ]

    func fetchHeaders(uids: [UInt32]) async throws -> [HeaderFetch] {
        guard let set = Self.uidSet(uids) else { return [] }
        let header = SectionSpecifier(kind: .headerFields(Self.headerFields))
        let attributes: [FetchAttribute] = [.uid, .flags, .modificationSequence, .internalDate, .rfc822Size, .bodySection(peek: true, header, nil)]
        return Self.fetches(in: try await run(.uidFetch(.set(set), attributes, []))).map {
            HeaderFetch(uid: $0.uid ?? 0, flags: $0.flags, modSeq: $0.modSeq, internalDate: $0.internalDate, size: $0.size, header: $0.data)
        }.filter { $0.uid != 0 }
    }

    struct FlagUpdate: Sendable, Equatable {
        var uid: UInt32
        var flags: Set<String>
    }

    /// Flags changed since `modSeq` and, with QRESYNC, UIDs expunged since then.
    func changes(since modSeq: UInt64, vanished: Bool) async throws -> (flags: [FlagUpdate], vanished: [UInt32]) {
        var modifiers: [FetchModifier] = [.changedSince(ChangedSinceModifier(modificationSequence: ModificationSequenceValue(integerLiteral: modSeq)))]
        if vanished { modifiers.append(.other(KeyValue(key: "VANISHED", value: nil))) }
        let responses = try await run(.uidFetch(.set(.all), [.uid, .flags, .modificationSequence], modifiers))
        var gone: [UInt32] = []
        for response in responses {
            if case .untagged(.messageData(.vanishedEarlier(let set))) = response { gone += Self.values(of: set) }
            if case .untagged(.messageData(.vanished(let set))) = response { gone += Self.values(of: set) }
        }
        let updates = Self.fetches(in: responses).compactMap { fetch in fetch.uid.map { FlagUpdate(uid: $0, flags: fetch.flags) } }
        return (updates, gone)
    }

    /// RFC822.SIZE and BODYSTRUCTURE of one message; throws `noSuchMessage` when it is gone.
    func structure(of uid: UInt32) async throws -> (size: Int?, structure: BodyStructure?) {
        guard let set = Self.uidSet([uid]) else { throw IMAPSessionError.noSuchMessage }
        let fetches = Self.fetches(in: try await run(.uidFetch(.set(set), [.uid, .rfc822Size, .bodyStructure(extensions: true)], [])))
        guard let fetch = fetches.first(where: { $0.uid == uid }) ?? fetches.first else { throw IMAPSessionError.noSuchMessage }
        return (fetch.size, fetch.structure)
    }

    /// The bytes of each section of one message, in order; throws `noSuchMessage` when the
    /// server sends none of them back (the message is gone).
    func sections(_ sections: [SectionSpecifier], of uid: UInt32) async throws -> [Data] {
        guard let set = Self.uidSet([uid]) else { throw IMAPSessionError.noSuchMessage }
        let attributes = sections.map { FetchAttribute.bodySection(peek: true, $0, nil) }
        let responses = try await run(.uidFetch(.set(set), [.uid] + attributes, []))
        var collected: [SectionSpecifier: Data] = [:]
        var current: SectionSpecifier?
        for response in responses {
            guard case .fetch(let event) = response else { continue }
            switch event {
            case .streamingBegin(let kind, _):
                if case .body(let section, _) = kind { current = section }
                if let current { collected[current] = collected[current] ?? Data() }
            case .streamingBytes(let bytes):
                if let current { collected[current]?.append(contentsOf: bytes.readableBytesView) }
            case .streamingEnd:
                current = nil
            default:
                break
            }
        }
        guard sections.contains(where: { collected[$0] != nil }) else { throw IMAPSessionError.noSuchMessage }
        return sections.map { collected[$0] ?? Data() }
    }

    enum IdleEvent: Sendable, Equatable {
        case exists, expunged, flagsChanged
    }

    /// IDLE for `duration`, then DONE; DONE must be answered within `doneTimeout` or the
    /// connection is presumed dead (iCloud goes quiet after about 30 minutes). A BYE or a closed
    /// connection ends it with an error. Events don't move the deadline.
    func idle(for duration: Duration, doneTimeout: Duration, onEvent: @escaping @Sendable (IdleEvent) -> Void) async throws {
        let tag = makeTag()
        try await send(.tagged(TaggedCommand(tag: tag, command: .idleStart)))
        let remainingTime = clock.countdown(duration)
        var started = false
        while true {
            let remaining = remainingTime()
            if started, remaining <= .zero {
                try await send(.idleDone)
                _ = try await awaitTagged(tag, timeout: doneTimeout)
                return
            }
            let response: Response
            do {
                response = try await responses.next(timeout: started ? remaining : Self.responseTimeout)
            } catch IMAPSessionError.timeout where started {
                continue
            }
            switch response {
            case .idleStarted:
                started = true
            case .untagged(.mailboxData(.exists)):
                onEvent(.exists)
            case .untagged(.messageData(.expunge)), .untagged(.messageData(.vanished)), .untagged(.messageData(.vanishedEarlier)):
                onEvent(.expunged)
            case .fetch(.finish):
                onEvent(.flagsChanged)
            case .fatal(let text), .untagged(.conditionalState(.bye(let text))):
                throw IMAPSessionError.serverClosed(text.text)
            case .tagged(let tagged) where tagged.tag == tag:
                throw IMAPSessionError.commandFailed(code: nil, text: "IDLE ended by the server: \(tagged.state)")
            default:
                continue
            }
        }
    }

    func logout() async {
        let tag = makeTag()
        try? await send(.tagged(TaggedCommand(tag: tag, command: .logout)))
        _ = try? await awaitTagged(tag, timeout: .seconds(10))
        await close()
    }

    // MARK: Plumbing

    private func makeTag() -> Command.Tag {
        defer { nextTag += 1 }
        return Command.Tag("F\(nextTag)")!
    }

    private func send(_ part: CommandStreamPart) async throws {
        try await channel.writeAndFlush(IMAPClientHandler.Message.part(part))
    }

    private func run(_ command: Command) async throws -> [Response] {
        let tag = makeTag()
        try await send(.tagged(TaggedCommand(tag: tag, command: command)))
        return try await awaitTagged(tag, timeout: Self.responseTimeout)
    }

    private func awaitTagged(_ tag: Command.Tag, timeout: Duration) async throws -> [Response] {
        var collected: [Response] = []
        while true {
            let response = try await responses.next(timeout: timeout)
            switch response {
            case .tagged(let tagged) where tagged.tag == tag:
                switch tagged.state {
                case .ok: return collected
                case .no(let text), .bad(let text):
                    throw IMAPSessionError.commandFailed(code: text.code.map { String(describing: $0).uppercased() }, text: text.text)
                }
            case .fatal(let text), .untagged(.conditionalState(.bye(let text))):
                throw IMAPSessionError.serverClosed(text.text)
            default:
                collected.append(response)
            }
        }
    }

    // MARK: Reading responses

    private static func name(_ capability: Capability) -> String {
        (capability.name + (capability.value.map { "=\($0)" } ?? "")).uppercased()
    }

    private static func capabilities(in text: ResponseText) -> [String] {
        if case .capability(let list) = text.code { return list.map(name) }
        return []
    }

    private static func uidSet(_ uids: [UInt32]) -> MessageIdentifierSetNonEmpty<UID>? {
        var set = MessageIdentifierSet<UID>()
        for uid in uids {
            if let value = UID(exactly: uid) { set.insert(value) }
        }
        return MessageIdentifierSetNonEmpty(set: set)
    }

    private static func values(of set: MessageIdentifierSet<UID>) -> [UInt32] {
        set.ranges.flatMap { range in (range.lowerBound.rawValue...range.upperBound.rawValue).map { $0 } }
    }

    struct Fetched {
        var uid: UInt32?
        var flags: Set<String> = []
        var modSeq: UInt64?
        var internalDate: Date?
        var size: Int?
        var structure: BodyStructure?
        var data = Data()
    }

    /// Assembles FETCH responses, which arrive as a stream of attribute events per message.
    private static func fetches(in responses: [Response]) -> [Fetched] {
        var all: [Fetched] = []
        var current: Fetched?
        for response in responses {
            guard case .fetch(let event) = response else { continue }
            switch event {
            case .start, .startUID:
                current = Fetched()
                if case .startUID(let uid) = event { current?.uid = UInt32(uid) }
            case .simpleAttribute(let attribute):
                switch attribute {
                case .uid(let uid): current?.uid = UInt32(uid)
                case .flags(let flags): current?.flags = Set(flags.map { String(describing: $0).lowercased() })
                case .fetchModificationSequence(let value): current?.modSeq = UInt64(value)
                case .internalDate(let date): current?.internalDate = Self.date(from: date)
                case .rfc822Size(let size): current?.size = size
                case .body(.valid(let structure), _): current?.structure = structure
                default: break
                }
            case .streamingBytes(let bytes):
                current?.data.append(contentsOf: bytes.readableBytesView)
            case .streamingBegin, .streamingEnd:
                break
            case .finish:
                if let finished = current { all.append(finished) }
                current = nil
            }
        }
        return all
    }

    private static func date(from date: ServerMessageDate) -> Date? {
        let parts = date.components
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: parts.zoneMinutes * 60) ?? .gmt
        return calendar.date(from: DateComponents(
            year: parts.year, month: parts.month, day: parts.day, hour: parts.hour, minute: parts.minute, second: parts.second))
    }
}

extension Clock where Duration == Swift.Duration {
    /// The time left until `duration` from now. A method rather than a generic function, so an
    /// `any Clock` opens through member access (with Foundation imported, passing one to a
    /// generic parameter fails to open on this toolchain).
    func countdown(_ duration: Duration) -> @Sendable () -> Duration {
        let deadline = now.advanced(by: duration)
        return { self.now.duration(to: deadline) }
    }
}

/// Responses from the channel, read one at a time with a deadline on the injected clock.
final class ResponseQueue: Sendable {
    private struct State {
        var buffered: [Response] = []
        var ended: IMAPSessionError?
        var waiter: CheckedContinuation<Response, any Error>?
        var timer: Task<Void, Never>?
        var waiterID = 0
    }

    private let state = NIOLockedValueBox(State())
    private let clock: any Clock<Duration>

    init(clock: any Clock<Duration>) {
        self.clock = clock
    }

    func push(_ response: Response) {
        let waiter = state.withLockedValue { state in
            guard state.waiter != nil else {
                state.buffered.append(response)
                return nil as CheckedContinuation<Response, any Error>?
            }
            return Self.takeWaiter(&state)
        }
        waiter?.resume(returning: response)
    }

    func end(_ error: IMAPSessionError) {
        let waiter = state.withLockedValue { state in
            if state.ended == nil { state.ended = error }
            return Self.takeWaiter(&state)
        }
        waiter?.resume(throwing: error)
    }

    /// The waiting reader, with its timer stopped.
    private static func takeWaiter(_ state: inout State) -> CheckedContinuation<Response, any Error>? {
        state.timer?.cancel()
        state.timer = nil
        defer { state.waiter = nil }
        return state.waiter
    }

    func next(timeout: Duration) async throws -> Response {
        let clock = self.clock
        return try await withCheckedThrowingContinuation { continuation in
            let (immediate, id): (Result<Response, any Error>?, Int) = state.withLockedValue { state in
                if !state.buffered.isEmpty { return (.success(state.buffered.removeFirst()), 0) }
                if let ended = state.ended { return (.failure(ended), 0) }
                state.waiterID += 1
                state.waiter = continuation
                return (nil, state.waiterID)
            }
            if let immediate {
                continuation.resume(with: immediate)
                return
            }
            let timer = Task { [weak self] in
                do { try await clock.sleep(for: timeout) } catch { return }
                self?.expire(id)
            }
            let stale = state.withLockedValue { state in
                guard state.waiterID == id, state.waiter != nil else { return true }
                state.timer = timer
                return false
            }
            if stale { timer.cancel() }
        }
    }

    private func expire(_ id: Int) {
        let waiter = state.withLockedValue { state in
            guard state.waiterID == id, state.waiter != nil else { return nil as CheckedContinuation<Response, any Error>? }
            return Self.takeWaiter(&state)
        }
        waiter?.resume(throwing: IMAPSessionError.timeout)
    }
}

/// Hands each parsed response to the queue; a closed channel or a parse error ends it.
final class ResponseForwarder: ChannelInboundHandler {
    typealias InboundIn = Response

    private let queue: ResponseQueue

    init(_ queue: ResponseQueue) {
        self.queue = queue
    }

    func channelRead(context: ChannelHandlerContext, data: NIOAny) {
        queue.push(unwrapInboundIn(data))
    }

    func channelInactive(context: ChannelHandlerContext) {
        queue.end(.connectionClosed)
        context.fireChannelInactive()
    }

    /// A transport failure (Network.framework reports a reset before closing) is a dropped
    /// connection, which the next pass retries; anything else, such as a reply the parser
    /// rejects, is unexpected. Only the error's type is kept, never its contents.
    func errorCaught(context: ChannelHandlerContext, error: any Error) {
        let isTransport = error is NWError || error is ChannelError || error is IOError
        if let secure = SecureConnectionError.from(error) {
            queue.end(.secureConnection(secure))
        } else {
            queue.end(isTransport ? .connectionClosed : .unexpected(String(describing: type(of: error))))
        }
        context.close(promise: nil)
    }
}
