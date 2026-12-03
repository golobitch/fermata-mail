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
    /// The part's number as IMAP numbers sections ("2", "2.1"), for fetching it on open (task 2.8).
    public var partRef: String?

    public init(filename: String, mimeType: String, byteCount: Int, partRef: String? = nil) {
        self.filename = filename
        self.mimeType = mimeType
        self.byteCount = byteCount
        self.partRef = partRef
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

/// An image carried in the message itself, for a `cid:` source in its HTML (task 2.7a).
public struct InlinePart: Sendable, Hashable {
    /// Without the angle brackets.
    public var contentID: String
    public var mimeType: String
    public var data: Data

    public init(contentID: String, mimeType: String, data: Data) {
        self.contentID = contentID
        self.mimeType = mimeType
        self.data = data
    }
}

/// A backend that can fetch single parts of a message (task 2.7a), beside PLAN.md's
/// `MailBackend`, which stays as fixed.
public protocol PartFetching: Sendable {
    /// Image parts with a Content-ID: no SVG, none over 2 MiB, at most 10 MiB in all (plan call 10).
    func inlineParts(of message: RemoteMessage.ID) async throws -> [InlinePart]
    /// One attachment's decoded bytes, by the part reference the parser gave it (task 2.8).
    func attachment(partRef: String, of message: RemoteMessage.ID) async throws -> Data
}

/// A backend that also hears about changes as they happen (task 1.5: IMAP IDLE). The engine runs
/// a pass for each mailbox it yields.
public protocol MailPushing: Sendable {
    /// Ends when the backend stops.
    func changes() -> AsyncStream<RemoteMailbox.ID>
}

/// A backend that names how often the engine polls it (task 3.3a: Gmail, which has no push
/// without a server, every 60 s). Others are polled at the engine's interval.
public protocol MailPolling: Sendable {
    var pollInterval: Duration { get }
}

/// A change made at the provider (task 2.2). Each one is safe to repeat: a flag set twice is
/// set, and a copy already moved stays moved (RF2-2, RF2-4).
public enum MailAction: Sendable, Hashable {
    case setSeen(Bool, [RemoteMessage.ID])
    case setFlagged(Bool, [RemoteMessage.ID])
    /// Each copy moves from its own mailbox to this one.
    case move([RemoteMessage.ID], to: RemoteMailbox.ID)
    /// Stores the draft in Drafts, then removes older copies with the same Message-ID.
    case saveDraft(Data, messageIDHeader: String)
    case deleteDraft(messageIDHeader: String)
}

/// A message ready to go (task 2.3): the bytes from `MIMEBuilder`, and who receives it.
public struct OutgoingMessage: Sendable, Hashable {
    public var messageIDHeader: String
    public var from: EmailAddress
    /// To, Cc and Bcc, for the envelope. Bcc is never in `bytes`.
    public var recipients: [EmailAddress]
    public var bytes: Data

    public init(messageIDHeader: String, from: EmailAddress, recipients: [EmailAddress], bytes: Data) {
        self.messageIDHeader = messageIDHeader
        self.from = from
        self.recipients = recipients
        self.bytes = bytes
    }
}

/// PLAN.md's `MailBackend`: the read half from phase 1, `apply` and `send` from phase 2.
public protocol MailBackend: Sendable {
    var accountID: Account.ID { get }
    func listMailboxes() async throws -> [RemoteMailbox]
    func fetchChanges(in mailbox: RemoteMailbox.ID, since cursor: SyncCursor?) async throws -> MailChangeSet
    func fetchBody(of message: RemoteMessage.ID) async throws -> RawMessage
    func apply(_ action: MailAction) async throws
    /// Returns the copy in Sent. Sends nothing if Sent already holds the Message-ID (RF-1).
    func send(_ message: OutgoingMessage) async throws -> RemoteMessage.ID
}
