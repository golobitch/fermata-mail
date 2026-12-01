import Foundation

/// The operations the spike asks of each candidate (plan, task 1.3). Both the replay tests and
/// the live run drive a candidate only through this protocol, so the two are compared like for like.
public protocol SpikeSession: Sendable {
    /// CAPABILITY, as the server lists it (atoms upper-cased).
    func capabilities() async throws -> [String]
    /// AUTHENTICATE PLAIN, with SASL-IR when the server offers it.
    func authenticatePlain(user: String, password: String) async throws
    /// LOGIN, the fallback when PLAIN is refused.
    func login(user: String, password: String) async throws
    /// ENABLE QRESYNC; returns what the server reported as enabled (empty when it says nothing).
    func enableQResync() async throws -> [String]
    /// LIST "" "*": every mailbox name, decoded from modified UTF-7.
    func listMailboxes() async throws -> [String]
    /// SELECT with CONDSTORE.
    func select(_ mailbox: String) async throws -> MailboxStatus
    /// FETCH by sequence number: UID, FLAGS, MODSEQ, BODYSTRUCTURE and the Message-ID header.
    func fetchHeaders(sequence: ClosedRange<Int>) async throws -> [FetchedMessage]
    /// UID FETCH 1:* (UID FLAGS) (CHANGEDSINCE modSeq).
    func fetchChanged(since modSeq: UInt64) async throws -> [FetchedMessage]
    /// IDLE until `duration` passes (then DONE) or the server ends it (then throws).
    func idle(for duration: Duration, onEvent: @escaping @Sendable (IdleEvent) -> Void) async throws
    func logout() async throws
}

public struct MailboxStatus: Sendable, Equatable, CustomStringConvertible {
    public var uidValidity: UInt32?
    public var uidNext: UInt32?
    public var highestModSeq: UInt64?
    public var exists: Int?

    public init(uidValidity: UInt32? = nil, uidNext: UInt32? = nil, highestModSeq: UInt64? = nil, exists: Int? = nil) {
        self.uidValidity = uidValidity
        self.uidNext = uidNext
        self.highestModSeq = highestModSeq
        self.exists = exists
    }

    public var description: String {
        "UIDVALIDITY \(uidValidity.map(String.init) ?? "–"), UIDNEXT \(uidNext.map(String.init) ?? "–"), "
            + "HIGHESTMODSEQ \(highestModSeq.map(String.init) ?? "–"), EXISTS \(exists.map(String.init) ?? "–")"
    }
}

public struct FetchedMessage: Sendable, Equatable {
    public var uid: UInt32?
    public var messageID: String?
    public var flags: [String]
    public var modSeq: UInt64?
    /// Whether a BODYSTRUCTURE came back and parsed.
    public var hasBodyStructure: Bool

    public init(uid: UInt32?, messageID: String?, flags: [String], modSeq: UInt64?, hasBodyStructure: Bool) {
        self.uid = uid
        self.messageID = messageID
        self.flags = flags
        self.modSeq = modSeq
        self.hasBodyStructure = hasBodyStructure
    }
}

public enum IdleEvent: Sendable, Equatable {
    case exists(Int)
    case expunge(Int)
    case flagsChanged
    case other(String)
}

public enum SpikeError: Error, Equatable, CustomStringConvertible {
    /// The server sent BYE.
    case serverClosed(String)
    /// The connection went away without a BYE.
    case connectionClosed
    case timeout
    case commandFailed(String)
    case unexpected(String)

    public var description: String {
        switch self {
        case .serverClosed(let text): "server closed the connection (BYE \(text))"
        case .connectionClosed: "connection closed without BYE"
        case .timeout: "timed out"
        case .commandFailed(let text): "command failed: \(text)"
        case .unexpected(let text): "unexpected: \(text)"
        }
    }
}

/// Extracts the Message-ID from a header block (folded lines allowed).
public func messageIDHeader(in headers: [UInt8]) -> String? {
    let text = String(decoding: headers, as: UTF8.self)
    var unfolded: [String] = []
    for line in text.split(omittingEmptySubsequences: true, whereSeparator: { $0 == "\r\n" || $0 == "\n" }) {
        if let first = line.first, first == " " || first == "\t", !unfolded.isEmpty {
            unfolded[unfolded.count - 1] += " " + line.trimmingCharacters(in: .whitespaces)
        } else {
            unfolded.append(String(line))
        }
    }
    for line in unfolded {
        let parts = line.split(separator: ":", maxSplits: 1)
        if parts.count == 2, parts[0].trimmingCharacters(in: .whitespaces).lowercased() == "message-id" {
            return parts[1].trimmingCharacters(in: .whitespaces)
        }
    }
    return nil
}
