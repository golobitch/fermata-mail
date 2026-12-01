import FermataCore
import Foundation
import Network
import NIOCore

/// Why an SMTP exchange stopped (task 2.3). Never carries the password.
public enum SMTPError: Error, Sendable {
    /// The server answered with a code the exchange didn't expect; the text is the server's.
    case reply(code: Int, text: String)
    /// Larger than the server accepts (its EHLO SIZE, or a 552 reply).
    case tooLarge(limit: Int, service: String)
    case connectionClosed
    case timeout
    case unexpected(String)
    case secureConnection(SecureConnectionError)
}

/// One reply: its code and every line of it.
struct SMTPReply: Sendable {
    var code: Int
    var lines: [String]
    var text: String { lines.map { String($0.dropFirst(4)) }.joined(separator: " ") }
}

/// One SMTP connection (task 2.3), written on swift-nio with no SMTP library, as the IMAP
/// decision record says. One command at a time; replies are read line by line from a
/// `ReplyQueue`, with timeouts on the injected clock.
actor SMTPSession {
    static let replyTimeout: Duration = .seconds(60)
    /// RFC 5321 gives the reply to the end of DATA ten minutes.
    static let dataTimeout: Duration = .seconds(600)

    private let channel: any Channel
    private let lines: ReplyQueue<String>
    /// EHLO keywords, upper-cased, with their parameters ("SIZE" → "28319744").
    private(set) var capabilities: [String: String] = [:]

    private init(channel: any Channel, lines: ReplyQueue<String>) {
        self.channel = channel
        self.lines = lines
    }

    static func prepare(on channel: any Channel, clock: any Clock<Duration>) async throws -> SMTPSession {
        let lines = ReplyQueue<String>(clock: clock, timeout: SMTPError.timeout)
        try await channel.eventLoop.submit {
            try addHandlers(to: channel.pipeline.syncOperations, lines: lines)
        }.get()
        return SMTPSession(channel: channel, lines: lines)
    }

    static func attach(to channel: any Channel, lines: ReplyQueue<String>) -> SMTPSession {
        SMTPSession(channel: channel, lines: lines)
    }

    static func addHandlers(to pipeline: ChannelPipeline.SynchronousOperations, lines: ReplyQueue<String>) throws {
        try pipeline.addHandler(SMTPLineHandler(lines))
    }

    var sizeLimit: Int? { capabilities["SIZE"].flatMap(Int.init) }

    func greeting() async throws {
        _ = try await expect([220])
    }

    /// Introduces the client by address literal, so the Mac's name never leaves it.
    func ehlo() async throws {
        let reply = try await command("EHLO [127.0.0.1]", expecting: [250])
        capabilities = [:]
        for line in reply.lines.dropFirst() {
            let words = line.dropFirst(4).split(separator: " ", maxSplits: 1)
            guard let keyword = words.first else { continue }
            capabilities[keyword.uppercased()] = words.count > 1 ? String(words[1]) : ""
        }
    }

    func authenticatePlain(user: String, password: String) async throws {
        let token = Data([0] + Array(user.utf8) + [0] + Array(password.utf8)).base64EncodedString()
        try await write("AUTH PLAIN \(token)\r\n")
        _ = try await expect([235])
    }

    /// MAIL FROM, one RCPT TO per recipient, then the message, dot-stuffed.
    func transfer(from: String, to recipients: [String], data: Data) async throws {
        _ = try await command("MAIL FROM:<\(from)>" + (sizeLimit == nil ? "" : " SIZE=\(data.count)"), expecting: [250])
        for recipient in recipients {
            _ = try await command("RCPT TO:<\(recipient)>", expecting: [250, 251])
        }
        _ = try await command("DATA", expecting: [354])
        try await write(Self.dotStuffed(data))
        _ = try await expect([250], timeout: Self.dataTimeout)
    }

    func quit() async {
        _ = try? await command("QUIT", expecting: [221])
    }

    func close() async {
        try? await channel.close()
    }

    /// RFC 5321 4.5.2: a line that starts with "." gets another; the message ends in CRLF and ".".
    static func dotStuffed(_ data: Data) -> Data {
        var out = Data(capacity: data.count + 16)
        var atLineStart = true
        var previous: UInt8 = 0
        for byte in data {
            if atLineStart, byte == UInt8(ascii: ".") { out.append(UInt8(ascii: ".")) }
            out.append(byte)
            atLineStart = previous == 0x0D && byte == 0x0A
            previous = byte
        }
        if !out.isEmpty, !(out.count >= 2 && out[out.count - 2] == 0x0D && out[out.count - 1] == 0x0A) {
            out.append(contentsOf: [0x0D, 0x0A])
        }
        out.append(contentsOf: Array(".\r\n".utf8))
        return out
    }

    // MARK: Replies

    private func command(_ line: String, expecting codes: Set<Int>) async throws -> SMTPReply {
        try await write(line + "\r\n")
        return try await expect(codes)
    }

    private func expect(_ codes: Set<Int>, timeout: Duration = replyTimeout) async throws -> SMTPReply {
        let reply = try await nextReply(timeout: timeout)
        guard codes.contains(reply.code) else { throw SMTPError.reply(code: reply.code, text: reply.text) }
        return reply
    }

    /// Lines up to one whose fourth character is a space ("250 OK"); "250-…" continues.
    private func nextReply(timeout: Duration) async throws -> SMTPReply {
        var collected: [String] = []
        while true {
            let line = try await lines.next(timeout: timeout)
            collected.append(line)
            guard line.count >= 3, let code = Int(line.prefix(3)) else { throw SMTPError.unexpected("a malformed reply") }
            let separator = line.dropFirst(3).first
            if separator == nil || separator == " " { return SMTPReply(code: code, lines: collected) }
        }
    }

    private func write(_ text: String) async throws {
        try await write(Data(text.utf8))
    }

    private func write(_ data: Data) async throws {
        var buffer = channel.allocator.buffer(capacity: data.count)
        buffer.writeBytes(data)
        try await channel.writeAndFlush(buffer)
    }
}

/// Splits the server's bytes into lines for the queue; a closed channel or a transport error ends it.
final class SMTPLineHandler: ChannelInboundHandler {
    typealias InboundIn = ByteBuffer

    private let lines: ReplyQueue<String>
    private var pending: [UInt8] = []

    init(_ lines: ReplyQueue<String>) {
        self.lines = lines
    }

    func channelRead(context: ChannelHandlerContext, data: NIOAny) {
        pending += unwrapInboundIn(data).readableBytesView
        var start = 0
        var index = 0
        while index + 1 < pending.count {
            if pending[index] == 0x0D, pending[index + 1] == 0x0A {
                lines.push(String(decoding: pending[start..<index], as: UTF8.self))
                start = index + 2
                index += 2
            } else {
                index += 1
            }
        }
        pending.removeFirst(start)
    }

    func channelInactive(context: ChannelHandlerContext) {
        lines.end(SMTPError.connectionClosed)
        context.fireChannelInactive()
    }

    func errorCaught(context: ChannelHandlerContext, error: any Error) {
        if let secure = SecureConnectionError.from(error) {
            lines.end(SMTPError.secureConnection(secure))
        } else if error is NWError || error is ChannelError || error is IOError {
            lines.end(SMTPError.connectionClosed)
        } else {
            lines.end(SMTPError.unexpected(String(describing: type(of: error))))
        }
        context.close(promise: nil)
    }
}
