import Foundation
import Network
import NIOConcurrencyHelpers
import NIOCore
import NIOIMAP
import NIOTransportServices
import SpikeShared

/// Candidate A: swift-nio-imap's parser and client handler, our own session on top.
/// One command at a time; IDLE with a deadline; BYE and a dropped connection end the session.
public actor IMAPSessionA: SpikeSession {
    /// The largest response line (literals aside) the handler buffers: room for a BODYSTRUCTURE
    /// with hundreds of parts, where the 8 KiB default fails (issue #895).
    static let maximumLineSize = 1 << 20
    static let commandTimeout: Duration = .seconds(60)

    private let channel: any Channel
    private let responses: ResponseQueue
    private var nextTag = 1

    private init(channel: any Channel, responses: ResponseQueue) {
        self.channel = channel
        self.responses = responses
    }

    /// Puts the IMAP handlers on `channel`. Tests pass a `NIOAsyncTestingChannel`.
    public static func prepare(on channel: any Channel) async throws -> IMAPSessionA {
        let responses = ResponseQueue()
        try await channel.eventLoop.submit {
            try channel.pipeline.syncOperations.addHandler(IMAPClientHandler(maximumBufferSize: maximumLineSize))
            try channel.pipeline.syncOperations.addHandler(ResponseForwarder(responses))
        }.get()
        return IMAPSessionA(channel: channel, responses: responses)
    }

    /// Connects over Network.framework with TLS 1.2 or later and the system trust store.
    public static func connect(host: String, port: Int) async throws -> IMAPSessionA {
        let group = NIOTSEventLoopGroup.singleton
        let tls = NWProtocolTLS.Options()
        sec_protocol_options_set_min_tls_protocol_version(tls.securityProtocolOptions, .TLSv12)
        let channel = try await NIOTSConnectionBootstrap(group: group)
            .connectTimeout(.seconds(20))
            .tlsOptions(tls)
            .connect(host: host, port: port)
            .get()
        let session = try await prepare(on: channel)
        try await session.waitForGreeting()
        return session
    }

    public func waitForGreeting() async throws {
        let greeting = try await responses.next(timeout: Self.commandTimeout)
        switch greeting {
        case .untagged(.conditionalState(.ok)), .untagged(.conditionalState(.preauth)):
            return
        case .fatal(let text):
            throw SpikeError.serverClosed(text.text)
        default:
            throw SpikeError.unexpected("greeting: \(greeting)")
        }
    }

    // MARK: Commands

    public func capabilities() async throws -> [String] {
        let responses = try await run(.capability)
        return responses.flatMap { response -> [String] in
            if case .untagged(.capabilityData(let capabilities)) = response { return capabilities.map(Self.name) }
            return []
        }
    }

    public func authenticatePlain(user: String, password: String) async throws {
        var credentials = ByteBuffer()
        credentials.writeBytes([0] + Array(user.utf8) + [0] + Array(password.utf8))
        _ = try await run(.authenticate(mechanism: .plain, initialResponse: InitialResponse(credentials)))
    }

    public func login(user: String, password: String) async throws {
        _ = try await run(.login(username: user, password: password))
    }

    public func enableQResync() async throws -> [String] {
        let responses = try await run(.enable([.qresync]))
        return responses.flatMap { response -> [String] in
            if case .untagged(.enableData(let capabilities)) = response { return capabilities.map(Self.name) }
            return []
        }
    }

    public func listMailboxes() async throws -> [String] {
        let responses = try await run(.list(nil, reference: MailboxName(ByteBuffer()), .mailbox(ByteBuffer(string: "*"))))
        return responses.compactMap { response in
            guard case .untagged(.mailboxData(.list(let info))) = response else { return nil }
            return info.path.displayStringComponents().joined(separator: "/")
        }
    }

    public func select(_ mailbox: String) async throws -> SpikeShared.MailboxStatus {
        let name = mailbox.uppercased() == "INBOX" ? MailboxName.inbox : MailboxName(ByteBuffer(string: mailbox))
        var status = SpikeShared.MailboxStatus()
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
        return status
    }

    public func fetchHeaders(sequence: ClosedRange<Int>) async throws -> [FetchedMessage] {
        guard let lower = SequenceNumber(exactly: sequence.lowerBound), let upper = SequenceNumber(exactly: sequence.upperBound) else {
            return []
        }
        let header = SectionSpecifier(kind: .headerFields(["MESSAGE-ID"]))
        let attributes: [FetchAttribute] = [.uid, .flags, .modificationSequence, .bodyStructure(extensions: true), .bodySection(peek: true, header, nil)]
        let set = MessageIdentifierSetNonEmpty(set: MessageIdentifierSet(lower...upper))!
        return Self.messages(in: try await run(.fetch(.set(set), attributes, [])))
    }

    public func fetchChanged(since modSeq: UInt64) async throws -> [FetchedMessage] {
        let modifier = ChangedSinceModifier(modificationSequence: ModificationSequenceValue(integerLiteral: modSeq))
        return Self.messages(in: try await run(.uidFetch(.set(.all), [.uid, .flags], [.changedSince(modifier)])))
    }

    public func idle(for duration: Duration, onEvent: @escaping @Sendable (IdleEvent) -> Void) async throws {
        let tag = makeTag()
        try await send(.tagged(TaggedCommand(tag: tag, command: .idleStart)))
        let deadline = ContinuousClock.now + duration
        var started = false
        while true {
            let remaining = deadline - ContinuousClock.now
            let response: Response
            do {
                response = try await responses.next(timeout: started ? max(remaining, .zero) : Self.commandTimeout)
            } catch SpikeError.timeout where started {
                // Watchdog: DONE must be answered promptly, or the connection is dead.
                try await send(.idleDone)
                try await awaitTagged(tag)
                return
            }
            switch response {
            case .idleStarted:
                started = true
            case .untagged(.mailboxData(.exists(let count))):
                onEvent(.exists(count))
            case .untagged(.messageData(.expunge(let number))):
                onEvent(.expunge(Int(number)))
            case .fetch(.finish):
                onEvent(.flagsChanged)
            case .fetch:
                continue
            case .fatal(let text), .untagged(.conditionalState(.bye(let text))):
                // 0.5.0 delivers a BYE during IDLE as an untagged `bye` status, not `.fatal`.
                throw SpikeError.serverClosed(text.text)
            case .tagged(let tagged) where tagged.tag == tag:
                throw SpikeError.commandFailed("IDLE ended by the server: \(tagged.state)")
            default:
                onEvent(.other(String(describing: response).prefix(80).description))
            }
        }
    }

    public func logout() async throws {
        let tag = makeTag()
        try await send(.tagged(TaggedCommand(tag: tag, command: .logout)))
        do {
            while true {
                let response = try await responses.next(timeout: .seconds(10))
                if case .tagged(let tagged) = response, tagged.tag == tag { return }
            }
        } catch SpikeError.connectionClosed {
            return
        }
    }

    // MARK: Plumbing

    private func makeTag() -> Command.Tag {
        defer { nextTag += 1 }
        return Command.Tag("F\(nextTag)")!
    }

    private func send(_ part: CommandStreamPart) async throws {
        try await channel.writeAndFlush(IMAPClientHandler.Message.part(part))
    }

    /// Sends a command and collects its untagged responses until its tagged completion.
    private func run(_ command: Command) async throws -> [Response] {
        let tag = makeTag()
        try await send(.tagged(TaggedCommand(tag: tag, command: command)))
        return try await awaitTagged(tag)
    }

    @discardableResult
    private func awaitTagged(_ tag: Command.Tag) async throws -> [Response] {
        var collected: [Response] = []
        while true {
            let response = try await responses.next(timeout: Self.commandTimeout)
            switch response {
            case .tagged(let tagged) where tagged.tag == tag:
                if case .ok = tagged.state { return collected }
                throw SpikeError.commandFailed("\(tagged.state)")
            case .fatal(let text), .untagged(.conditionalState(.bye(let text))):
                throw SpikeError.serverClosed(text.text)
            default:
                collected.append(response)
            }
        }
    }

    private static func name(_ capability: Capability) -> String {
        (capability.name + (capability.value.map { "=\($0)" } ?? "")).uppercased()
    }

    /// Assembles FETCH responses, which arrive as a stream of attribute events per message.
    private static func messages(in responses: [Response]) -> [FetchedMessage] {
        var messages: [FetchedMessage] = []
        var current: FetchedMessage?
        var header: [UInt8] = []
        for response in responses {
            guard case .fetch(let event) = response else { continue }
            switch event {
            case .start, .startUID:
                current = FetchedMessage(uid: nil, messageID: nil, flags: [], modSeq: nil, hasBodyStructure: false)
                header = []
            case .simpleAttribute(let attribute):
                switch attribute {
                case .uid(let uid): current?.uid = UInt32(uid)
                case .flags(let flags): current?.flags = flags.map { String(describing: $0) }
                case .fetchModificationSequence(let value): current?.modSeq = UInt64(value)
                case .body: current?.hasBodyStructure = true
                default: break
                }
            case .streamingBytes(let bytes):
                header += Array(buffer: bytes)
            case .streamingBegin, .streamingEnd:
                break
            case .finish:
                if var message = current {
                    message.messageID = messageIDHeader(in: header)
                    messages.append(message)
                }
                current = nil
            }
        }
        return messages
    }
}

/// Responses from the channel, waited for one at a time with an optional deadline.
final class ResponseQueue: Sendable {
    private struct State {
        var buffered: [Response] = []
        var ended: SpikeError?
        var waiter: CheckedContinuation<Response, any Error>?
        var waiterID = 0
    }

    private let state = NIOLockedValueBox(State())

    func push(_ response: Response) {
        let waiter: CheckedContinuation<Response, any Error>? = state.withLockedValue { state in
            if let waiter = state.waiter {
                state.waiter = nil
                return waiter
            }
            state.buffered.append(response)
            return nil
        }
        waiter?.resume(returning: response)
    }

    func end(_ error: SpikeError) {
        let waiter: CheckedContinuation<Response, any Error>? = state.withLockedValue { state in
            if state.ended == nil { state.ended = error }
            defer { state.waiter = nil }
            return state.waiter
        }
        waiter?.resume(throwing: error)
    }

    func next(timeout: Duration) async throws -> Response {
        try await withCheckedThrowingContinuation { continuation in
            let immediate: Result<Response, any Error>?
            let id: Int
            (immediate, id) = state.withLockedValue { state in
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
            Task { [weak self] in
                try? await Task.sleep(for: timeout)
                self?.expire(id)
            }
        }
    }

    private func expire(_ id: Int) {
        let waiter: CheckedContinuation<Response, any Error>? = state.withLockedValue { state in
            guard state.waiterID == id, let waiter = state.waiter else { return nil }
            state.waiter = nil
            return waiter
        }
        waiter?.resume(throwing: SpikeError.timeout)
    }
}

/// Hands each parsed response to the queue; a closed channel ends it.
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

    func errorCaught(context: ChannelHandlerContext, error: any Error) {
        queue.end(.unexpected(String(describing: error)))
        context.close(promise: nil)
    }
}
