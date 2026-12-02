import FermataCore
import Foundation
import NIOIMAP

/// iCloud and other IMAP accounts. The read path (task 1.5): mailboxes, changes in batches,
/// bodies, and new mail through IDLE. The write path (task 2.3): flags, moves, drafts, and
/// sending over SMTP with the copy in Sent. One connection for commands, one more for IDLE,
/// one per message sent. The password is read at each sign-in and never kept.
public actor IMAPBackend: MailBackend, MailPushing, PartFetching {
    static let batchSize = 200
    /// Messages up to this size are fetched whole; larger ones fetch their text parts only.
    static let wholeBodyLimit = 1 << 20
    /// After a send, how long to look for the server's own copy in Sent before appending one
    /// (plan call 6): five checks a second apart.
    static let sentCopyChecks = 5
    static let sentCopyInterval: Duration = .seconds(1)

    public nonisolated let accountID: Account.ID
    private let server: IMAPServerSettings
    private let password: @Sendable () throws -> String
    private let connector: IMAPConnector
    private let smtp: SMTPServerSettings?
    private let smtpConnector: SMTPConnector
    private let clock: any Clock<Duration>
    private var session: IMAPSession?
    /// Final review C1: the sync worker, the outbox runner and part fetches all call this one
    /// backend, and the actor lets them interleave at every await. Callers take turns, first
    /// come first served, so one command sequence runs at a time on the one connection.
    private var inUse = false
    /// Final review I2: Message-IDs the SMTP server accepted while the app runs. A retry after
    /// a later error (a dropped connection while the copy in Sent is made) never sends again.
    private var accepted: Set<String> = []
    private var waiting: [CheckedContinuation<Void, Never>] = []
    /// UIDVALIDITY of the mailbox the session has selected, for body fetches that skip SELECT.
    private var selectedValidity: UInt32?

    public init(accountID: Account.ID, server: IMAPServerSettings, password: @escaping @Sendable () throws -> String,
                connector: IMAPConnector = .network, smtp: SMTPServerSettings? = nil, smtpConnector: SMTPConnector = .network,
                clock: any Clock<Duration> = ContinuousClock()) {
        self.accountID = accountID
        self.server = server
        self.password = password
        self.connector = connector
        self.smtp = smtp
        self.smtpConnector = smtpConnector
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

    public func apply(_ action: MailAction) async throws {
        try await perform { session in
            switch action {
            case .setSeen(let seen, let copies): try await setFlag(.seen, seen, copies, session)
            case .setFlagged(let flagged, let copies): try await setFlag(.flagged, flagged, copies, session)
            case .move(let copies, let destination): try await move(copies, to: destination.rawValue, session)
            case .saveDraft(let bytes, let header): try await saveDraft(bytes, messageIDHeader: header, session)
            case .deleteDraft(let header): try await removeCopies(of: header, in: try await mailbox(.drafts, session), keepingNewest: false, session)
            }
        }
    }

    /// RF-1: a message whose Message-ID is already in Sent is not sent again. After the SMTP
    /// server accepts it, the server's own copy is looked for; without one, a copy is appended.
    public func send(_ message: OutgoingMessage) async throws -> RemoteMessage.ID {
        guard let smtp else { throw BackendError.permanent(underlying: IMAPWriteError.noSMTP) }
        let sent = try await perform { session in try await mailbox(.sent, session) }
        if let copy = try await perform({ session in try await copy(of: message.messageIDHeader, in: sent, session) }) {
            return copy
        }
        if !accepted.contains(message.messageIDHeader) {
            try await SMTPSending.send(message, server: smtp, password: try password(), connector: smtpConnector, clock: clock)
            accepted.insert(message.messageIDHeader)
        }
        for _ in 0..<Self.sentCopyChecks {
            try await clock.sleep(for: Self.sentCopyInterval)
            if let copy = try await perform({ session in try await copy(of: message.messageIDHeader, in: sent, session) }) {
                return copy
            }
        }
        return try await perform { session in
            try await session.append(message.bytes, to: sent, flags: [.seen])
            guard let copy = try await copy(of: message.messageIDHeader, in: sent, session) else {
                throw BackendError.transient(underlying: IMAPWriteError.sentCopyMissing)
            }
            return copy
        }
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
            // Task 2.8: a large message that is only an attachment is listed, not downloaded.
            if let structure, case .singlepart(let part) = structure, (size ?? 0) > Self.wholeBodyLimit,
                !Self.mediaType(of: part).hasPrefix("text/")
            {
                return RawMessage(bytes: Data("Content-Type: text/plain; charset=utf-8\r\n\r\n".utf8),
                                  omittedAttachments: [Self.described(part, path: [1])])
            }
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
        if inUse {
            await withCheckedContinuation { waiting.append($0) }
        } else {
            inUse = true
        }
        defer {
            if waiting.isEmpty { inUse = false } else { waiting.removeFirst().resume() }
        }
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

    // MARK: Inline images (task 2.7a)

    static let inlinePartLimit = 2 << 20
    static let inlineTotalLimit = 10 << 20

    public func inlineParts(of message: RemoteMessage.ID) async throws -> [InlinePart] {
        guard let ref = IMAPMessageRef(message.rawValue) else { return [] }
        return try await perform { session in
            if let status = try await session.select(ref.mailbox, force: false) { selectedValidity = status.uidValidity }
            guard selectedValidity == ref.uidValidity else { return [] }
            guard let structure = try await session.structure(of: ref.uid).structure else { return [] }
            var wanted: [(path: [Int], id: String, type: String, encoding: String?)] = []
            var total = 0
            for (path, part) in Self.leaves(of: structure, path: []) {
                let type = Self.mediaType(of: part)
                guard type.hasPrefix("image/"), type != "image/svg+xml", let id = part.fields.id else { continue }
                let encoding = part.fields.encoding.map { String(describing: $0).lowercased() }
                let size = encoding == "base64" ? part.fields.octetCount * 3 / 4 : part.fields.octetCount
                guard size <= Self.inlinePartLimit, total + size <= Self.inlineTotalLimit else { continue }
                total += size
                wanted.append((path, id.trimmingCharacters(in: CharacterSet(charactersIn: "<> ")), type, encoding))
            }
            guard !wanted.isEmpty else { return [] }
            let fetched = try await session.sections(wanted.map { SectionSpecifier(part: .init($0.path), kind: .complete) }, of: ref.uid)
            return zip(wanted, fetched).map { part, bytes in
                InlinePart(contentID: part.id, mimeType: part.type, data: TransferDecoding.decode(bytes, encoding: part.encoding))
            }
        }
    }

    /// Task 2.8: one part, decoded with the transfer encoding BODYSTRUCTURE gives it.
    public func attachment(partRef: String, of message: RemoteMessage.ID) async throws -> Data {
        guard let ref = IMAPMessageRef(message.rawValue) else {
            throw BackendError.permanent(underlying: IMAPSessionError.unexpected("unreadable message reference"))
        }
        let path = partRef.split(separator: ".").compactMap { Int($0) }
        return try await perform { session in
            if let status = try await session.select(ref.mailbox, force: false) { selectedValidity = status.uidValidity }
            guard selectedValidity == ref.uidValidity, !path.isEmpty else { throw IMAPSessionError.noSuchMessage }
            let structure = try await session.structure(of: ref.uid).structure
            let leaf = structure.flatMap { Self.leaves(of: $0, path: []).first { $0.0 == path }?.1 }
            let encoding = leaf?.fields.encoding.map { String(describing: $0).lowercased() }
            let bytes = try await session.sections([SectionSpecifier(part: .init(path), kind: .complete)], of: ref.uid)[0]
            return TransferDecoding.decode(bytes, encoding: encoding)
        }
    }

    // MARK: Writing (task 2.3)

    /// Runs `work` on each source mailbox's UIDs with that mailbox selected. A UID from before
    /// a UIDVALIDITY change may name another message now, so it is left alone.
    private func forEachMailbox(_ copies: [RemoteMessage.ID], _ session: IMAPSession,
                                _ work: (String, [UInt32]) async throws -> Void) async throws {
        var order: [String] = []
        var groups: [String: [IMAPMessageRef]] = [:]
        for copy in copies {
            guard let ref = IMAPMessageRef(copy.rawValue) else { continue }
            if groups[ref.mailbox] == nil { order.append(ref.mailbox) }
            groups[ref.mailbox, default: []].append(ref)
        }
        for mailbox in order {
            guard let status = try await session.select(mailbox) else { continue }
            selectedValidity = status.uidValidity
            let uids = (groups[mailbox] ?? []).filter { $0.uidValidity == status.uidValidity }.map(\.uid)
            if !uids.isEmpty { try await work(mailbox, uids) }
        }
    }

    private func setFlag(_ flag: Flag, _ on: Bool, _ copies: [RemoteMessage.ID], _ session: IMAPSession) async throws {
        try await forEachMailbox(copies, session) { _, uids in try await session.uidStore(uids, add: on, flags: [flag]) }
    }

    /// Plan call 4. With MOVE, one command. Without it (iCloud): the copy is made only where
    /// the destination lacks the Message-ID, then just these UIDs are expunged, so a replay
    /// leaves one copy (RF2-2), and a message already gone is done (RF2-4).
    private func move(_ copies: [RemoteMessage.ID], to destination: String, _ session: IMAPSession) async throws {
        let canMove = await session.capabilities.contains("MOVE")
        try await forEachMailbox(copies, session) { source, uids in
            if canMove {
                try await session.uidMove(uids, to: destination)
                return
            }
            let present = try await session.fetchHeaders(uids: uids)
            guard !present.isEmpty else { return }
            let sourceValidity = selectedValidity
            selectedValidity = try await session.select(destination)?.uidValidity
            var missing: [UInt32] = []
            for fetched in present {
                if let messageID = HeaderParser.parse(fetched.header).messageID,
                    try await !session.uidSearch(header: "Message-ID", value: messageID).isEmpty
                {
                    continue
                }
                missing.append(fetched.uid)
            }
            guard let status = try await session.select(source), status.uidValidity == sourceValidity else { return }
            selectedValidity = status.uidValidity
            if !missing.isEmpty { try await session.uidCopy(missing, to: destination) }
            let moved = present.map(\.uid)
            try await session.uidStore(moved, add: true, flags: [.deleted])
            try await session.uidExpunge(moved)
        }
    }

    /// Appends the new version, then removes older copies with the same Message-ID.
    private func saveDraft(_ bytes: Data, messageIDHeader: String, _ session: IMAPSession) async throws {
        let drafts = try await mailbox(.drafts, session)
        try await session.append(bytes, to: drafts, flags: [.draft, .seen])
        try await removeCopies(of: messageIDHeader, in: drafts, keepingNewest: true, session)
    }

    private func removeCopies(of messageIDHeader: String, in mailbox: String, keepingNewest: Bool, _ session: IMAPSession) async throws {
        guard let status = try await session.select(mailbox) else { return }
        selectedValidity = status.uidValidity
        var uids = try await session.uidSearch(header: "Message-ID", value: messageIDHeader).sorted()
        if keepingNewest { uids = Array(uids.dropLast()) }
        guard !uids.isEmpty else { return }
        try await session.uidStore(uids, add: true, flags: [.deleted])
        try await session.uidExpunge(uids)
    }

    /// The newest copy of the Message-ID in the mailbox, if there is one.
    private func copy(of messageIDHeader: String, in mailbox: String, _ session: IMAPSession) async throws -> RemoteMessage.ID? {
        guard let status = try await session.select(mailbox) else { return nil }
        selectedValidity = status.uidValidity
        guard let uid = try await session.uidSearch(header: "Message-ID", value: messageIDHeader).max() else { return nil }
        return RemoteMessage.ID(rawValue: IMAPMessageRef(mailbox: mailbox, uidValidity: status.uidValidity, uid: uid).rawValue)
    }

    private func mailbox(_ role: Mailbox.Role, _ session: IMAPSession) async throws -> String {
        guard let found = try await session.list().first(where: { MailboxRoles.role(of: $0) == role }) else {
            throw BackendError.permanent(underlying: IMAPWriteError.noMailbox(role))
        }
        return found.rawName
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
        var message = IncomingMessage(
            remoteUID: IMAPMessageRef(mailbox: mailbox, uidValidity: validity, uid: fetch.uid).rawValue,
            messageIDHeader: headers.messageID, inReplyTo: headers.inReplyTo, references: headers.references,
            providerThreadID: nil, from: headers.from ?? EmailAddress(name: nil, address: ""), to: headers.to, cc: headers.cc,
            subject: headers.subject, snippet: "", date: headers.date ?? fetch.internalDate ?? Date(timeIntervalSince1970: 0),
            isRead: fetch.flags.contains("\\seen"), isFlagged: fetch.flags.contains("\\flagged"),
            listUnsubscribe: headers.listUnsubscribe, listUnsubscribePost: headers.listUnsubscribePost, listID: headers.listID,
            authentication: headers.authentication)
        message.replyTo = headers.replyTo
        return message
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
                omitted.append(Self.described(part, path: path))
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

    /// A part left on the server, as an attachment the parser lists (with its section, task 2.8).
    private static func described(_ part: BodyStructure.Singlepart, path: [Int]) -> ParsedAttachment {
        let filename = part.extension?.dispositionAndLanguage?.disposition?.filename
            ?? part.fields.parameters.first { $0.key.lowercased() == "name" }?.value
        let base64 = part.fields.encoding.map { String(describing: $0).lowercased() } == "base64"
        return ParsedAttachment(
            filename: filename ?? "Untitled", mimeType: mediaType(of: part),
            byteCount: base64 ? part.fields.octetCount * 3 / 4 : part.fields.octetCount,
            partRef: path.map(String.init).joined(separator: "."))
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

/// Why a write couldn't start (task 2.3).
enum IMAPWriteError: Error {
    case noMailbox(Mailbox.Role)
    case noSMTP
    case sentCopyMissing
}
