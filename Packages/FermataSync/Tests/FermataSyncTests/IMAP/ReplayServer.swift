import FermataSync
import Foundation
import Network
import NIOCore
import NIOEmbedded
import Synchronization

/// One step of a scripted IMAP session (from the task 1.3 spike).
enum ReplayStep: Sendable {
    /// Bytes the server sends; `<tag>` becomes the tag of the last scripted client command.
    case server(String)
    /// The command the client must send next, by name ("CAPABILITY", "FETCH", "DONE"); "UID " is
    /// ignored. Other commands sent first get a plain OK and are recorded as unscripted.
    case client(String)
    /// The server stops answering until the connection closes (a dead connection).
    case silence
    case close
    /// The network fails under the connection, as Network.framework reports a reset.
    case transportError
    /// TLS fails with this status, as Network.framework reports an untrusted certificate.
    case tlsFailure(OSStatus)
    /// The literal the client sends after the server's "+", sized by the "{n}" that ends its
    /// last command line (APPEND, task 2.3), then the CRLF that ends the command.
    case literal
}

/// Plays the server side of a script on a socket-free `NIOAsyncTestingChannel`.
actor ReplayServer {
    private(set) var clientLines: [String] = []
    private(set) var unscripted: [String] = []
    /// Each literal the client sent, as its lines.
    private(set) var literals: [[String]] = []
    private let channel: NIOAsyncTestingChannel
    private var pending = ""
    private var lines: [String] = []
    private var isReady = false
    private var readyWaiter: CheckedContinuation<Void, Never>?

    init(channel: NIOAsyncTestingChannel) {
        self.channel = channel
    }

    func markReady() {
        isReady = true
        readyWaiter?.resume()
        readyWaiter = nil
    }

    func run(_ steps: [ReplayStep]) async throws {
        if !isReady { await withCheckedContinuation { readyWaiter = $0 } }
        var tag = "*"
        for step in steps {
            switch step {
            case .server(let text):
                try await send(text.replacing("<tag>", with: tag))
            case .client(let expected):
                let commandTag = try await awaitCommand(expected)
                if expected != "DONE" { tag = commandTag }
            case .silence:
                return
            case .close:
                try await channel.close()
                return
            case .transportError:
                channel.pipeline.fireErrorCaught(NWError.posix(.ECONNRESET))
                return
            case .tlsFailure(let status):
                channel.pipeline.fireErrorCaught(NWError.tls(status))
                return
            case .literal:
                try await readLiteral()
            }
        }
    }

    private func awaitCommand(_ expected: String) async throws -> String {
        while true {
            let line = try await nextLine()
            if expected == "DONE" {
                if line == "DONE" { return "*" }
                unscripted.append(line)
                continue
            }
            let tokens = line.split(separator: " ", maxSplits: 1)
            let tag = tokens.first.map(String.init) ?? ""
            let rest = tokens.count > 1 ? tokens[1].uppercased() : ""
            let name = rest.hasPrefix("UID ") ? String(rest.dropFirst(4)) : rest
            if name.hasPrefix(expected) { return tag }
            unscripted.append(line)
            try await send("\(tag) OK unscripted command accepted\r\n")
        }
    }

    private func readLiteral() async throws {
        guard let last = clientLines.last, let open = last.lastIndex(of: "{"),
            let size = Int(last[last.index(after: open)...].prefix { $0.isNumber })
        else { throw IMAPTestError.noLiteral }
        var lines: [String] = []
        var count = 0
        while count < size {
            let line = try await nextLine()
            lines.append(line)
            count += line.utf8.count + 2
        }
        literals.append(lines)
        if count == size { _ = try await nextLine() }
    }

    private func send(_ text: String) async throws {
        var buffer = channel.allocator.buffer(capacity: text.utf8.count)
        buffer.writeString(text)
        try await channel.writeInbound(buffer)
    }

    private func nextLine() async throws -> String {
        while lines.isEmpty {
            let buffer = try await channel.waitForOutboundWrite(as: ByteBuffer.self)
            pending += String(buffer: buffer)
            while let range = pending.range(of: "\r\n") {
                lines.append(String(pending[..<range.lowerBound]))
                pending.removeSubrange(..<range.upperBound)
            }
        }
        let line = lines.removeFirst()
        clientLines.append(line)
        return line
    }
}

/// Hands each new connection the next script, as an `IMAPConnector` for the backend.
final class ReplayConnections: Sendable {
    private struct State {
        var scripts: [[ReplayStep]]
        var servers: [ReplayServer] = []
        var runs: [Task<Void, any Error>] = []
        var byChannel: [ObjectIdentifier: ReplayServer] = [:]
    }

    private let state: Mutex<State>

    init(_ scripts: [ReplayStep]...) {
        state = Mutex(State(scripts: scripts))
    }

    var connector: IMAPConnector {
        .channel(open: { try await self.open() }, ready: { channel in await self.ready(channel) })
    }

    var servers: [ReplayServer] { state.withLock { $0.servers } }

    /// Waits for every started script to finish.
    func finish() async throws {
        for run in state.withLock({ $0.runs }) { try await run.value }
    }

    private func open() async throws -> any Channel {
        let channel = NIOAsyncTestingChannel()
        try await channel.connect(to: SocketAddress(ipAddress: "127.0.0.1", port: 993))
        let server = ReplayServer(channel: channel)
        let script: [ReplayStep]? = state.withLock { state in
            guard !state.scripts.isEmpty else { return nil }
            state.servers.append(server)
            state.byChannel[ObjectIdentifier(channel)] = server
            return state.scripts.removeFirst()
        }
        guard let script else { throw IMAPTestError.noMoreConnections }
        let run = Task { try await server.run(script) }
        state.withLock { $0.runs.append(run) }
        return channel
    }

    private func ready(_ channel: any Channel) async {
        let server = state.withLock { $0.byChannel[ObjectIdentifier(channel as AnyObject)] }
        await server?.markReady()
    }
}

enum IMAPTestError: Error {
    case noMoreConnections
    case noLiteral
}
