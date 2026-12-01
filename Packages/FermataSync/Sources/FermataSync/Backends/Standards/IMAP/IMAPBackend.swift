import FermataCore
import Foundation
import NIOIMAP

/// The read path of iCloud and other IMAP accounts (task 1.5): mailboxes, changes in batches,
/// bodies, and new mail through IDLE. One connection for commands, one more for IDLE. The
/// password is read at each sign-in and never kept.
public actor IMAPBackend: MailBackend, MailPushing {
    static let batchSize = 200
    /// Messages up to this size are fetched whole; larger ones fetch their text parts only.
    static let wholeBodyLimit = 1 << 20

    public nonisolated let accountID: Account.ID
    private let server: IMAPServerSettings
    private let password: @Sendable () throws -> String
    private let connector: IMAPConnector
    private let clock: any Clock<Duration>
    private var session: IMAPSession?
    /// UIDVALIDITY of the mailbox the session has selected, for body fetches that skip SELECT.
    private var selectedValidity: UInt32?

    public init(accountID: Account.ID, server: IMAPServerSettings, password: @escaping @Sendable () throws -> String,
                connector: IMAPConnector = .network, clock: any Clock<Duration> = ContinuousClock()) {
        self.accountID = accountID
        self.server = server
        self.password = password
        self.connector = connector
        self.clock = clock
    }

    // MARK: MailBackend

    public func listMailboxes() async throws -> [RemoteMailbox] {
        try await perform { session in
            try await session.list().filter(MailboxRoles.isListed).map {
                RemoteMailbox(id: RemoteMailbox.ID(rawValue: $0.rawName), name: $0.displayName, role: MailboxRoles.role(of: $0))
            }
        }
    }

    public func fetchChanges(in mailbox: RemoteMailbox.ID, since cursor: SyncCursor?) async throws -> MailChangeSet {
        try await perform { session in
            guard let status = try await session.select(mailbox.rawValue) else { throw BackendError.cursorInvalid }
            selectedValidity = status.uidValidity
            var state: IMAPCursor
            var flagChanges: [FlagChange] = []
            var removed: [String] = []
            if let cursor, let decoded = IMAPCursor(cursor) {
                guard decoded.uidValidity == status.uidValidity else { throw BackendError.cursorInvalid }
                state = decoded
                if state.pending == nil {
                    (flagChanges, removed) = try await incrementalChanges(session, mailbox: mailbox.rawValue, state: state)
                    if status.uidNext > state.uidNext || status.uidNext == 0 {
                        state.pendingUIDs = try await session.uids(from: state.uidNext)
                    }
                    state.highestModSeq = status.highestModSeq
                    state.uidNext = status.uidNext
                }
            } else {
                // First sync (or after a reset): every UID, fetched newest first in batches.
                state = IMAPCursor(
                    uidValidity: status.uidValidity, highestModSeq: status.highestModSeq, uidNext: status.uidNext,
                    pending: try await session.uids())
            }
            let pending = state.pendingUIDs.sorted(by: >)
            let batch = Array(pending.prefix(Self.batchSize))
            state.pendingUIDs = Array(pending.dropFirst(Self.batchSize))
            let fetched = batch.isEmpty ? [] : try await session.fetchHeaders(uids: batch)
            let upserted = fetched.map { incoming(from: $0, mailbox: mailbox.rawValue, validity: status.uidValidity) }
            return MailChangeSet(
                upserted: upserted, removedRemoteUIDs: removed, flagChanges: flagChanges,
                cursor: state.syncCursor, hasMore: state.pending != nil)
        }
    }

    /// The write path arrives in task 2.3; until then every action fails with a reason.
    public func apply(_ action: MailAction) async throws {
        throw BackendError.permanent(underlying: IMAPWriteNotBuilt())
    }

    public func send(_ message: OutgoingMessage) async throws -> RemoteMessage.ID {
        throw BackendError.permanent(underlying: IMAPWriteNotBuilt())
    }

    public func fetchBody(of message: RemoteMessage.ID) async throws -> RawMessage {
        guard let ref = IMAPMessageRef(message.rawValue) else {
            throw BackendError.permanent(underlying: IMAPSessionError.unexpected("unreadable message reference"))
        }
        return try await perform { session in
            if let status = try await session.select(ref.mailbox, force: false) { selectedValidity = status.uidValidity }
            guard selectedValidity == ref.uidValidity else {
                // The mailbox was rebuilt since; the next pass resyncs it (RF-2).
                throw BackendError.permanent(underlying: IMAPSessionError.unexpected("UIDVALIDITY changed"))
            }
            let (size, structure) = try await session.structure(of: ref.uid)
            guard let structure, case .multipart = structure, (size ?? 0) > Self.wholeBodyLimit else {
                return RawMessage(bytes: try await session.sections([SectionSpecifier()], of: ref.uid)[0])
            }
            return try await textParts(of: ref.uid, structure: structure, session: session)
        }
    }

    // MARK: MailPushing

    /// New mail in the INBOX, heard through IDLE on a second connection.
    public nonisolated func changes() -> AsyncStream<RemoteMailbox.ID> {
        IMAPIdleWatcher(server: server, password: password, connector: connector, clock: clock).start()
    }

    // MARK: Connection

    private func connected() async throws -> IMAPSession {
        if let session { return session }
        let fresh = try await connector.connect(to: server, clock: clock)
        do {
            try await fresh.authenticatePlain(user: server.user, password: try password())
            let capabilities = try await fresh.refreshCapabilities()
            if capabilities.contains("QRESYNC") { try await fresh.enableQResync() }
        } catch {
            await fresh.close()
            throw error
        }
        session = fresh
        selectedValidity = nil
        return fresh
    }

    /// Runs `work` on a signed-in session; a broken connection is dropped, so the next call
    /// connects again. Errors come out as `BackendError`.
    private func perform<T>(_ work: (IMAPSession) async throws -> T) async throws -> T {
        do {
            return try await work(try await connected())
        } catch {
            if IMAPErrors.dropsConnection(error), let broken = session {
                session = nil
                await broken.close()
            }
            throw IMAPErrors.map(error)
        }
    }

    // MARK: Changes

    private func incrementalChanges(_ session: IMAPSession, mailbox: String, state: IMAPCursor) async throws -> ([FlagChange], [String]) {
        let capabilities = await session.capabilities
        guard let modSeq = state.highestModSeq, capabilities.contains("CONDSTORE") || capabilities.contains("QRESYNC") else {
            return ([], [])
        }
        let qresync = capabilities.contains("QRESYNC")
        let (updates, vanished) = try await session.changes(since: modSeq, vanished: qresync)
        let flagChanges = updates.filter { $0.uid < state.uidNext }.map { update in
            FlagChange(
                remoteUID: IMAPMessageRef(mailbox: mailbox, uidValidity: state.uidValidity, uid: update.uid).rawValue,
                isRead: update.flags.contains("\\seen"), isFlagged: update.flags.contains("\\flagged"))
        }
        let removed = vanished.map { IMAPMessageRef(mailbox: mailbox, uidValidity: state.uidValidity, uid: $0).rawValue }
        return (flagChanges, removed)
    }

    private func incoming(from fetch: IMAPSession.HeaderFetch, mailbox: String, validity: UInt32) -> IncomingMessage {
        let headers = HeaderParser.parse(fetch.header)
        return IncomingMessage(
            remoteUID: IMAPMessageRef(mailbox: mailbox, uidValidity: validity, uid: fetch.uid).rawValue,
            messageIDHeader: headers.messageID, inReplyTo: headers.inReplyTo, references: headers.references,
            providerThreadID: nil, from: headers.from ?? EmailAddress(name: nil, address: ""), to: headers.to, cc: headers.cc,
            subject: headers.subject, snippet: "", date: headers.date ?? fetch.internalDate ?? Date(timeIntervalSince1970: 0),
            isRead: fetch.flags.contains("\\seen"), isFlagged: fetch.flags.contains("\\flagged"),
            listUnsubscribe: headers.listUnsubscribe, listUnsubscribePost: headers.listUnsubscribePost, listID: headers.listID,
            authentication: headers.authentication)
    }

    // MARK: Large bodies

    /// The text/plain and text/html parts only, rebuilt as one multipart/mixed message; every
    /// other part is described from BODYSTRUCTURE and stays on the server.
    private func textParts(of uid: UInt32, structure: BodyStructure, session: IMAPSession) async throws -> RawMessage {
        var text: [[Int]] = []
        var omitted: [ParsedAttachment] = []
        for (path, part) in Self.leaves(of: structure, path: []) {
            let type = Self.mediaType(of: part)
            let filename = part.extension?.dispositionAndLanguage?.disposition?.filename
                ?? part.fields.parameters.first { $0.key.lowercased() == "name" }?.value
            let isAttachment = part.extension?.dispositionAndLanguage?.disposition.map { String(describing: $0.kind).lowercased() } == "attachment"
            if (type == "text/plain" || type == "text/html"), !isAttachment, filename == nil {
                text.append(path)
            } else {
                let base64 = part.fields.encoding.map { String(describing: $0).lowercased() } == "base64"
                omitted.append(ParsedAttachment(
                    filename: filename ?? "Untitled", mimeType: type,
                    byteCount: base64 ? part.fields.octetCount * 3 / 4 : part.fields.octetCount))
            }
        }
        let sections = text.flatMap { path in
            [SectionSpecifier(part: .init(path), kind: .MIMEHeader), SectionSpecifier(part: .init(path), kind: .complete)]
        }
        let fetched = sections.isEmpty ? [] : try await session.sections(sections, of: uid)
        let boundary = "fermata-text-parts"
        var bytes = Data("Content-Type: multipart/mixed; boundary=\"\(boundary)\"\r\n\r\n".utf8)
        for index in stride(from: 0, to: fetched.count, by: 2) {
            bytes.append(Data("--\(boundary)\r\n".utf8))
            var header = fetched[index]
            if !header.suffix(4).elementsEqual([0x0D, 0x0A, 0x0D, 0x0A]) { header.append(Data("\r\n".utf8)) }
            bytes.append(header)
            bytes.append(fetched[index + 1])
            bytes.append(Data("\r\n".utf8))
        }
        bytes.append(Data("--\(boundary)--\r\n".utf8))
        return RawMessage(bytes: bytes, omittedAttachments: omitted)
    }

    private static func leaves(of structure: BodyStructure, path: [Int]) -> [([Int], BodyStructure.Singlepart)] {
        switch structure {
        case .singlepart(let part):
            return [(path.isEmpty ? [1] : path, part)]
        case .multipart(let multipart):
            return multipart.parts.enumerated().flatMap { index, child in leaves(of: child, path: path + [index + 1]) }
        }
    }

    private static func mediaType(of part: BodyStructure.Singlepart) -> String {
        switch part.kind {
        case .basic(let media): "\(String(describing: media.topLevel))/\(String(describing: media.sub))".lowercased()
        case .text(let text): "text/\(String(describing: text.mediaSubtype))".lowercased()
        case .message: "message/rfc822"
        }
    }
}

/// Task 2.2 placeholder: the IMAP write path is task 2.3.
struct IMAPWriteNotBuilt: Error {}
