import FermataSync
import Foundation
import NIOCore
import NIOEmbedded
import Synchronization

/// One step of a scripted SMTP session (task 2.3).
enum SMTPStep: Sendable {
    /// Bytes the server sends.
    case server(String)
    /// The next client line must start with this, ignoring case. Anything else ends the session.
    case client(String)
    /// The message after DATA, up to the line ".", kept as sent (still dot-stuffed).
    case data
    case close
}

/// Plays the server side of an SMTP script on a socket-free `NIOAsyncTestingChannel`.
actor SMTPReplayServer {
    private(set) var clientLines: [String] = []
    private(set) var dataLines: [String] = []
    private(set) var unexpected: [String] = []
    private let channel: NIOAsyncTestingChannel
    private var pending: [UInt8] = []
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

    func run(_ steps: [SMTPStep]) async throws {
        if !isReady { await withCheckedContinuation { readyWaiter = $0 } }
        for step in steps {
            switch step {
            case .server(let text):
                var buffer = channel.allocator.buffer(capacity: text.utf8.count)
                buffer.writeString(text)
                try await channel.writeInbound(buffer)
            case .client(let expected):
                let line = try await nextLine()
                clientLines.append(line)
                guard line.uppercased().hasPrefix(expected.uppercased()) else {
                    unexpected.append(line)
                    try await channel.close()
                    return
                }
            case .data:
                while true {
                    let line = try await nextLine()
                    if line == "." { break }
                    dataLines.append(line)
                }
            case .close:
                try await channel.close()
                return
            }
        }
    }

    /// The next line the client wrote, split on CRLF as bytes, so UTF-8 split across writes survives.
    private func nextLine() async throws -> String {
        while lines.isEmpty {
            let buffer = try await channel.waitForOutboundWrite(as: ByteBuffer.self)
            pending += buffer.readableBytesView
            var start = 0
            var index = 0
            while index + 1 < pending.count {
                if pending[index] == 0x0D, pending[index + 1] == 0x0A {
                    lines.append(String(decoding: pending[start..<index], as: UTF8.self))
                    start = index + 2
                    index += 2
                } else {
                    index += 1
                }
            }
            pending.removeFirst(start)
        }
        return lines.removeFirst()
    }
}

/// Hands each new SMTP connection the next script.
final class SMTPReplayConnections: Sendable {
    private struct State {
        var scripts: [[SMTPStep]]
        var servers: [SMTPReplayServer] = []
        var byChannel: [ObjectIdentifier: SMTPReplayServer] = [:]
    }

    private let state: Mutex<State>

    init(_ scripts: [SMTPStep]...) {
        state = Mutex(State(scripts: scripts))
    }

    var connector: SMTPConnector {
        .channel(open: { try await self.open() }, ready: { channel in await self.ready(channel) })
    }

    var servers: [SMTPReplayServer] { state.withLock { $0.servers } }
    var opened: Int { state.withLock { $0.servers.count } }

    private func open() async throws -> any Channel {
        let channel = NIOAsyncTestingChannel()
        try await channel.connect(to: SocketAddress(ipAddress: "127.0.0.1", port: 465))
        let server = SMTPReplayServer(channel: channel)
        let script: [SMTPStep]? = state.withLock { state in
            guard !state.scripts.isEmpty else { return nil }
            state.servers.append(server)
            state.byChannel[ObjectIdentifier(channel)] = server
            return state.scripts.removeFirst()
        }
        guard let script else { throw IMAPTestError.noMoreConnections }
        Task { try await server.run(script) }
        return channel
    }

    private func ready(_ channel: any Channel) async {
        let server = state.withLock { $0.byChannel[ObjectIdentifier(channel as AnyObject)] }
        await server?.markReady()
    }
}
