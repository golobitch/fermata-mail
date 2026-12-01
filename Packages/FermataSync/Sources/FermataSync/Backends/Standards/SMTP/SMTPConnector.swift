import FermataCore
import Foundation
import Network
import NIOCore
import NIOTransportServices

/// Where an account sends mail (task 2.3). `service` names it in messages to the person.
public struct SMTPServerSettings: Sendable, Equatable {
    public var host: String
    public var port: Int
    public var user: String
    public var service: String

    public init(host: String, port: Int, user: String, service: String) {
        self.host = host
        self.port = port
        self.user = user
        self.service = service
    }

    /// iCloud Mail: smtp.mail.me.com with implicit TLS on 465 (decided by the owner,
    /// 2026-12-01: Network.framework can't upgrade a connection with STARTTLS on 587).
    public static func iCloud(address: String) -> SMTPServerSettings {
        SMTPServerSettings(host: "smtp.mail.me.com", port: 465, user: address, service: "iCloud")
    }
}

/// How a session reaches the server: Network.framework TLS 1.2 or later, or a test channel.
public enum SMTPConnector: Sendable {
    case network
    case channel(open: @Sendable () async throws -> any Channel, ready: @Sendable (any Channel) async -> Void)

    func connect(to server: SMTPServerSettings, clock: any Clock<Duration>) async throws -> SMTPSession {
        let session: SMTPSession
        switch self {
        case .network:
            let tls = NWProtocolTLS.Options()
            sec_protocol_options_set_min_tls_protocol_version(tls.securityProtocolOptions, .TLSv12)
            let lines = ReplyQueue<String>(clock: clock, timeout: SMTPError.timeout)
            let channel = try await NIOTSConnectionBootstrap(group: NIOTSEventLoopGroup.singleton)
                .connectTimeout(.seconds(20))
                .tlsOptions(tls)
                .channelInitializer { channel in
                    channel.eventLoop.makeCompletedFuture {
                        try SMTPSession.addHandlers(to: channel.pipeline.syncOperations, lines: lines)
                    }
                }
                .connect(host: server.host, port: server.port)
                .get()
            session = SMTPSession.attach(to: channel, lines: lines)
        case .channel(let open, let ready):
            let channel = try await open()
            session = try await SMTPSession.prepare(on: channel, clock: clock)
            await ready(channel)
        }
        do {
            try await session.greeting()
        } catch {
            await session.close()
            throw error
        }
        return session
    }
}

/// Task 2.3: one message, sent over a connection of its own, with every failure mapped to a
/// `BackendError` the outbox runner understands.
enum SMTPSending {
    static func send(_ message: OutgoingMessage, server: SMTPServerSettings, password: String,
                     connector: SMTPConnector, clock: any Clock<Duration>) async throws {
        do {
            let session = try await connector.connect(to: server, clock: clock)
            do {
                try await session.ehlo()
                try await session.authenticatePlain(user: server.user, password: password)
                if let limit = await session.sizeLimit, message.bytes.count > limit {
                    await session.quit()
                    throw SMTPError.tooLarge(limit: limit, service: server.service)
                }
                try await session.transfer(from: message.from.address, to: message.recipients.map(\.address), data: message.bytes)
                await session.quit()
                await session.close()
            } catch {
                await session.close()
                throw error
            }
        } catch {
            throw map(error, limit: nil, service: server.service)
        }
    }

    static func map(_ error: any Error, limit: Int?, service: String) -> BackendError {
        if let backend = error as? BackendError { return backend }
        if let secure = SecureConnectionError.from(error) { return .permanent(underlying: secure) }
        guard let smtp = error as? SMTPError else { return .transient(underlying: error) }
        switch smtp {
        case .reply(let code, _) where code == 535 || code == 534:
            return .needsSignIn
        case .reply(552, _):
            return .permanent(underlying: SMTPError.tooLarge(limit: limit ?? 28_319_744, service: service))
        case .reply(let code, _) where code >= 500:
            return .permanent(underlying: smtp)
        case .reply, .connectionClosed, .timeout:
            return .transient(underlying: smtp)
        case .tooLarge, .unexpected:
            return .permanent(underlying: smtp)
        case .secureConnection(let secure):
            return .permanent(underlying: secure)
        }
    }
}
