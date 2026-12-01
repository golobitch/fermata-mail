import Foundation
import NIOCore
import NIOEmbedded

/// Plays the server side of a transcript on a socket-free `NIOAsyncTestingChannel`.
public actor ReplayServer {
    public private(set) var clientLines: [String] = []
    /// Commands the client sent that the transcript did not script; each got a plain OK.
    public private(set) var unscripted: [String] = []

    private let channel: NIOAsyncTestingChannel
    private var pending = ""
    private var lines: [String] = []
    private var isReady = false
    private var readyWaiter: CheckedContinuation<Void, Never>?

    public init(channel: NIOAsyncTestingChannel) {
        self.channel = channel
    }

    /// Call once the client's handlers are on the channel; `run` waits for it.
    public func markReady() {
        isReady = true
        readyWaiter?.resume()
        readyWaiter = nil
    }

    public func run(_ steps: [ReplayStep]) async throws {
        if !isReady { await withCheckedContinuation { readyWaiter = $0 } }
        var tag = "*"
        for step in steps {
            switch step {
            case .server(let text):
                try await send(text.replacing("<tag>", with: tag))
            case .client(let expected):
                let commandTag = try await awaitCommand(expected)
                // DONE has no tag of its own: the server answers with the IDLE command's tag.
                if expected != "DONE" { tag = commandTag }
            case .close:
                try await channel.close()
            }
        }
    }

    private func awaitCommand(_ expected: String) async throws -> String {
        while true {
            let line = try await nextLine()
            if expected == "DONE" {
                if line == "DONE" { return "*" }
            } else {
                let tokens = line.split(separator: " ", maxSplits: 1)
                let tag = tokens.first.map(String.init) ?? ""
                let rest = tokens.count > 1 ? tokens[1].uppercased() : ""
                let commandName = rest.hasPrefix("UID ") ? String(rest.dropFirst(4)) : rest
                if commandName.hasPrefix(expected) {
                    if expected == "AUTHENTICATE PLAIN", rest.split(separator: " ").count == 2 {
                        try await send("+ \r\n")
                        _ = try await nextLine()
                    }
                    return tag
                }
                unscripted.append(Self.shape(of: line))
                try await send("\(tag) OK unscripted command accepted\r\n")
                continue
            }
            unscripted.append(Self.shape(of: line))
        }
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
        clientLines.append(Self.shape(of: line))
        return line
    }

    /// The command without its arguments' secrets: AUTHENTICATE and LOGIN keep only their names.
    static func shape(of line: String) -> String {
        let upper = line.uppercased()
        if upper.contains(" AUTHENTICATE ") || upper.contains(" LOGIN ") {
            return line.split(separator: " ").prefix(3).joined(separator: " ") + " …"
        }
        return line.count > 160 ? String(line.prefix(160)) + "…" : line
    }
}
