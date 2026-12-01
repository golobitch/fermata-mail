import FermataCore
import Foundation
import Network
import NIOCore
import NIOTransportServices

/// Where an IMAP account lives and who signs in.
public struct IMAPServerSettings: Sendable, Equatable {
    public var host: String
    public var port: Int
    public var user: String

    public init(host: String, port: Int, user: String) {
        self.host = host
        self.port = port
        self.user = user
    }

    /// iCloud Mail: imap.mail.me.com:993, signing in with the full address (task 1.3).
    public static func iCloud(address: String) -> IMAPServerSettings {
        IMAPServerSettings(host: "imap.mail.me.com", port: 993, user: address)
    }
}

/// How a session reaches the server.
public enum IMAPConnector: Sendable {
    /// Network.framework, TLS 1.2 or later, the system trust store.
    case network
    /// Tests: `open` hands over a channel (a `NIOAsyncTestingChannel`); `ready` runs once the
    /// session's handlers are on it, so a scripted server can start talking.
    case channel(open: @Sendable () async throws -> any Channel, ready: @Sendable (any Channel) async -> Void)

    func connect(to server: IMAPServerSettings, clock: any Clock<Duration>) async throws -> IMAPSession {
        let session: IMAPSession
        switch self {
        case .network:
            let tls = NWProtocolTLS.Options()
            sec_protocol_options_set_min_tls_protocol_version(tls.securityProtocolOptions, .TLSv12)
            let responses = ResponseQueue(clock: clock)
            // The handlers go on in the initializer, so the greeting can't arrive before them.
            let channel = try await NIOTSConnectionBootstrap(group: NIOTSEventLoopGroup.singleton)
                .connectTimeout(.seconds(20))
                .tlsOptions(tls)
                .channelInitializer { channel in
                    channel.eventLoop.makeCompletedFuture {
                        try IMAPSession.addHandlers(to: channel.pipeline.syncOperations, responses: responses)
                    }
                }
                .connect(host: server.host, port: server.port)
                .get()
            session = IMAPSession.attach(to: channel, responses: responses, clock: clock)
        case .channel(let open, let ready):
            let channel = try await open()
            session = try await IMAPSession.prepare(on: channel, clock: clock)
            await ready(channel)
        }
        do {
            try await session.waitForGreeting()
        } catch {
            await session.close()
            throw error
        }
        return session
    }
}

/// A copy of a message on the server: `RemoteMessage.ID` and `IncomingMessage.remoteUID` hold
/// "<uidValidity>-<uid>-<mailbox>", with the mailbox last so dashes in its name are harmless.
struct IMAPMessageRef: Equatable {
    var mailbox: String
    var uidValidity: UInt32
    var uid: UInt32

    var rawValue: String { "\(uidValidity)-\(uid)-\(mailbox)" }

    init(mailbox: String, uidValidity: UInt32, uid: UInt32) {
        self.mailbox = mailbox
        self.uidValidity = uidValidity
        self.uid = uid
    }

    init?(_ rawValue: String) {
        let parts = rawValue.split(separator: "-", maxSplits: 2, omittingEmptySubsequences: false)
        guard parts.count == 3, let validity = UInt32(parts[0]), let uid = UInt32(parts[1]) else { return nil }
        self.init(mailbox: String(parts[2]), uidValidity: validity, uid: uid)
    }
}

/// Where a mailbox's sync stands, as JSON in `SyncCursor`. `pending` holds the UIDs still to
/// fetch (first sync, or new mail beyond one batch), as ranges.
struct IMAPCursor: Codable, Equatable {
    var uidValidity: UInt32
    var highestModSeq: UInt64?
    var uidNext: UInt32
    var pending: String?

    init(uidValidity: UInt32, highestModSeq: UInt64?, uidNext: UInt32, pending: [UInt32]) {
        self.uidValidity = uidValidity
        self.highestModSeq = highestModSeq
        self.uidNext = uidNext
        self.pending = pending.isEmpty ? nil : Self.ranges(pending)
    }

    init?(_ cursor: SyncCursor) {
        guard let decoded = try? JSONDecoder().decode(IMAPCursor.self, from: Data(cursor.rawValue.utf8)) else { return nil }
        self = decoded
    }

    var syncCursor: SyncCursor {
        SyncCursor(rawValue: String(decoding: (try? JSONEncoder().encode(self)) ?? Data(), as: UTF8.self))
    }

    var pendingUIDs: [UInt32] {
        get { pending.map(Self.uids(in:)) ?? [] }
        set { pending = newValue.isEmpty ? nil : Self.ranges(newValue) }
    }

    /// "1:400,402,500:510"
    static func ranges(_ uids: [UInt32]) -> String {
        var parts: [String] = []
        var start: UInt32?
        var previous: UInt32 = 0
        for uid in Set(uids).sorted() {
            if let first = start, uid == previous + 1 {
                previous = uid
                _ = first
                continue
            }
            if let first = start { parts.append(first == previous ? "\(first)" : "\(first):\(previous)") }
            start = uid
            previous = uid
        }
        if let first = start { parts.append(first == previous ? "\(first)" : "\(first):\(previous)") }
        return parts.joined(separator: ",")
    }

    static func uids(in ranges: String) -> [UInt32] {
        ranges.split(separator: ",").flatMap { part -> [UInt32] in
            let bounds = part.split(separator: ":").compactMap { UInt32($0) }
            if bounds.count == 2, bounds[0] <= bounds[1] { return Array(bounds[0]...bounds[1]) }
            return bounds.count == 1 ? bounds : []
        }
    }
}

/// Which role a listed mailbox plays: SPECIAL-USE when the server marks it, otherwise its name
/// (iCloud has no SPECIAL-USE). iCloud's "Notes" holds notes, not mail, and isn't listed.
enum MailboxRoles {
    static let hiddenNames: Set<String> = ["notes"]

    static func isListed(_ mailbox: IMAPSession.ListedMailbox) -> Bool {
        !mailbox.attributes.contains("\\noselect") && !hiddenNames.contains(mailbox.displayName.lowercased())
    }

    static func role(of mailbox: IMAPSession.ListedMailbox) -> Mailbox.Role? {
        let byAttribute: [String: Mailbox.Role] = [
            "\\sent": .sent, "\\drafts": .drafts, "\\trash": .trash, "\\junk": .junk, "\\archive": .archive,
        ]
        for (attribute, role) in byAttribute where mailbox.attributes.contains(attribute) { return role }
        switch mailbox.displayName.lowercased() {
        case "inbox": return .inbox
        case "sent messages", "sent": return .sent
        case "drafts": return .drafts
        case "deleted messages", "trash": return .trash
        case "junk", "spam": return .junk
        case "archive": return .archive
        default: return nil
        }
    }
}

/// How the engine should react to what went wrong (PLAN.md `BackendError`).
enum IMAPErrors {
    static func map(_ error: any Error) -> BackendError {
        if let backend = error as? BackendError { return backend }
        // Network.framework can fail the connect itself on TLS, before any channel exists.
        if let secure = SecureConnectionError.from(error) { return .permanent(underlying: secure) }
        guard let session = error as? IMAPSessionError else { return .transient(underlying: error) }
        switch session {
        case .commandFailed(let code, _) where code?.contains("AUTHENTICATIONFAILED") == true:
            return .needsSignIn
        case .commandFailed(let code, _) where code?.contains("UNAVAILABLE") == true || code?.contains("LIMIT") == true:
            return .rateLimited(retryAfter: .seconds(60))
        case .serverClosed, .connectionClosed, .timeout:
            return .transient(underlying: session)
        case .secureConnection(let secure):
            return .permanent(underlying: secure)
        case .commandFailed, .unexpected, .noSuchMessage:
            return .permanent(underlying: session)
        }
    }

    /// Whether the connection is no longer usable after this error.
    static func dropsConnection(_ error: any Error) -> Bool {
        switch error as? IMAPSessionError {
        case .commandFailed, .noSuchMessage: false
        default: !(error is BackendError)
        }
    }
}
