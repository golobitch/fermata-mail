import FermataCore
import Foundation

/// A mailbox as the provider names it.
public struct RemoteMailbox: Sendable, Hashable, Identifiable {
    public struct ID: Sendable, Hashable, Codable {
        public var rawValue: String
        public init(rawValue: String) { self.rawValue = rawValue }
    }

    public var id: ID
    public var name: String
    public var role: Mailbox.Role?

    public init(id: ID, name: String, role: Mailbox.Role?) {
        self.id = id
        self.name = name
        self.role = role
    }
}

/// Where a backend left off in a mailbox. Opaque to the engine; the backend encodes it.
public struct SyncCursor: Sendable, Hashable, Codable {
    public var rawValue: String
    public init(rawValue: String) { self.rawValue = rawValue }
}

/// One batch of changes from a mailbox. `hasMore` says another batch follows, so an
/// interrupted sync resumes from this batch's cursor (RF1-1).
public struct MailChangeSet: Sendable {
    public var upserted: [IncomingMessage]
    public var removedRemoteUIDs: [String]
    public var flagChanges: [FlagChange]
    public var cursor: SyncCursor
    public var hasMore: Bool

    public init(upserted: [IncomingMessage], removedRemoteUIDs: [String], flagChanges: [FlagChange] = [], cursor: SyncCursor, hasMore: Bool) {
        self.upserted = upserted
        self.removedRemoteUIDs = removedRemoteUIDs
        self.flagChanges = flagChanges
        self.cursor = cursor
        self.hasMore = hasMore
    }
}

public enum RemoteMessage {
    /// A copy of a message at the provider: what `IncomingMessage.remoteUID` holds.
    public struct ID: Sendable, Hashable, Codable {
        public var rawValue: String
        public init(rawValue: String) { self.rawValue = rawValue }
    }
}

/// An attachment the parser found, or one the backend left on the server.
public struct ParsedAttachment: Sendable, Hashable {
    public var filename: String
    public var mimeType: String
    public var byteCount: Int

    public init(filename: String, mimeType: String, byteCount: Int) {
        self.filename = filename
        self.mimeType = mimeType
        self.byteCount = byteCount
    }
}

/// A message as the provider sent it, for the MIME parser.
public struct RawMessage: Sendable {
    public var bytes: Data
    /// Parts the backend left on the server (described from BODYSTRUCTURE); the parser lists them.
    public var omittedAttachments: [ParsedAttachment]

    public init(bytes: Data, omittedAttachments: [ParsedAttachment] = []) {
        self.bytes = bytes
        self.omittedAttachments = omittedAttachments
    }
}

/// What the MIME parser makes of a `RawMessage`.
public struct ParsedBody: Sendable, Hashable {
    public var plainText: String?
    public var sanitizedHTML: String?
    public var snippet: String
    public var attachments: [ParsedAttachment]

    public init(plainText: String?, sanitizedHTML: String?, snippet: String, attachments: [ParsedAttachment]) {
        self.plainText = plainText
        self.sanitizedHTML = sanitizedHTML
        self.snippet = snippet
        self.attachments = attachments
    }
}

/// Turns raw mail into a body. Never throws: broken mail gets a fallback body (RF-4, task 1.4).
public typealias BodyParser = @Sendable (RawMessage) -> ParsedBody

/// Thrown by any backend call; the engine reacts by case (PLAN.md, "Interfaces between packages").
public enum BackendError: Error {
    case needsSignIn
    case cursorInvalid
    case rateLimited(retryAfter: Duration)
    case transient(underlying: any Error)
    case permanent(underlying: any Error)
}

/// A backend that also hears about changes as they happen (task 1.5: IMAP IDLE). The engine runs
/// a pass for each mailbox it yields.
public protocol MailPushing: Sendable {
    /// Ends when the backend stops.
    func changes() -> AsyncStream<RemoteMailbox.ID>
}

/// The read half of PLAN.md's `MailBackend`; `apply` and `send` join in tasks 2.2 and 2.3.
public protocol MailBackend: Sendable {
    var accountID: Account.ID { get }
    func listMailboxes() async throws -> [RemoteMailbox]
    func fetchChanges(in mailbox: RemoteMailbox.ID, since cursor: SyncCursor?) async throws -> MailChangeSet
    func fetchBody(of message: RemoteMessage.ID) async throws -> RawMessage
}
