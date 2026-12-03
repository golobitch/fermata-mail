import FermataCore
import Foundation

/// Google Workspace and Gmail accounts, over the Gmail API (phase 3). The read path (task 3.3a):
/// labels as mailboxes, a full pass through each label in pages, then Gmail's history, fetched
/// once for every mailbox that starts from the same point. Polled every 60 s: Gmail's push
/// needs a server (plan call 5). Bodies and attachments (task 3.3b) follow plan call 7. The write path and send come in 3.4.
public actor GmailBackend: MailBackend, MailPolling, PartFetching {
    /// The mailbox holding every message outside Spam and Trash: "All Mail" (plan question 2).
    static let allMail = "ALL"
    /// How long one history fetch serves the mailboxes that start from its point (plan call 1).
    static let historyLifetime: Duration = .seconds(30)
    static let requestsInFlight = 8

    public nonisolated let accountID: Account.ID
    public nonisolated var pollInterval: Duration { .seconds(60) }

    private let client: GmailClient
    private let timeline: Timeline
    /// History fetched lately, by the history ID it starts from.
    private var histories: [String: (fetchedAt: Duration, history: History)] = [:]

    public init(accountID: Account.ID, tokens: GoogleTokens, transport: any HTTPTransport = URLSessionTransport(),
                clock: any Clock<Duration> = ContinuousClock()) {
        self.accountID = accountID
        client = GmailClient(tokens: tokens, transport: transport, pacer: QuotaPacer(clock: clock))
        timeline = Timeline(clock)
    }

    // MARK: MailBackend

    /// Plan call 2: Inbox, Sent, Drafts, the user labels by name, Spam, Trash, then All Mail.
    /// Unread, Starred, Important, Chat and the categories are not mailboxes.
    public func listMailboxes() async throws -> [RemoteMailbox] {
        let labels = try await withGmailErrorsAsPermanent { try await client.labels() }
        let present = Set(labels.map(\.id))
        func system(_ id: String, _ name: String, _ role: Mailbox.Role) -> RemoteMailbox? {
            present.contains(id) ? RemoteMailbox(id: RemoteMailbox.ID(rawValue: id), name: name, role: role) : nil
        }
        let user = labels.filter { $0.type == "user" }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
            .map { RemoteMailbox(id: RemoteMailbox.ID(rawValue: $0.id), name: $0.name, role: nil) }
        return [system("INBOX", "Inbox", .inbox), system("SENT", "Sent", .sent), system("DRAFT", "Drafts", .drafts)].compactMap { $0 }
            + user
            + [system("SPAM", "Spam", .junk), system("TRASH", "Trash", .trash)].compactMap { $0 }
            + [RemoteMailbox(id: RemoteMailbox.ID(rawValue: Self.allMail), name: "All Mail", role: .archive)]
    }

    /// With no cursor, a full pass in pages; with one, the changes since its history ID (plan call 4).
    public func fetchChanges(in mailbox: RemoteMailbox.ID, since cursor: SyncCursor?) async throws -> MailChangeSet {
        try await withGmailErrorsAsPermanent {
            guard let cursor else {
                // Read before the first page, so changes made during the pass arrive with the next fetch.
                let start = try await client.profile().historyId
                return try await page(of: mailbox.rawValue, history: start, pageToken: nil)
            }
            guard let position = GmailCursor(cursor) else { throw BackendError.cursorInvalid }
            if let pageToken = position.page {
                return try await page(of: mailbox.rawValue, history: position.history, pageToken: pageToken)
            }
            return try await changes(in: mailbox.rawValue, since: position.history)
        }
    }

    /// Plan call 7: up to 1 MiB the whole message as `raw`; above it the text parts of
    /// `format=full`, with every other part listed to fetch on open. A message that is gone is
    /// `permanent`, as an IMAP message that vanished is.
    public func fetchBody(of message: RemoteMessage.ID) async throws -> RawMessage {
        let client = self.client, id = message.rawValue
        return try await withGmailErrorsAsPermanent {
            guard try await client.size(of: id) > IMAPBackend.wholeBodyLimit else {
                return RawMessage(bytes: try await client.raw(of: id))
            }
            return try await client.full(of: id).rebuilt { part in try await Self.bytes(of: part, in: id, client) }
        }
    }

    /// Image parts with a Content-ID: no SVG, none over 2 MiB, 10 MiB in all (as IMAP, task 2.7a).
    public func inlineParts(of message: RemoteMessage.ID) async throws -> [InlinePart] {
        let client = self.client, id = message.rawValue
        return try await withGmailErrorsAsPermanent {
            let payload: GmailMessage.Payload?
            do { payload = try await client.full(of: id).payload } catch GmailError.notFound { return [] }
            var parts: [InlinePart] = []
            var total = 0
            for (_, part) in payload?.leaves() ?? [] {
                let type = part.mimeType?.lowercased() ?? ""
                guard type.hasPrefix("image/"), type != "image/svg+xml",
                    let contentID = part.header("Content-ID")?.trimmingCharacters(in: CharacterSet(charactersIn: "<> \t")), !contentID.isEmpty
                else { continue }
                let size = part.body?.size ?? 0
                guard size <= IMAPBackend.inlinePartLimit, total + size <= IMAPBackend.inlineTotalLimit else { continue }
                total += size
                parts.append(InlinePart(contentID: contentID, mimeType: type, data: try await Self.bytes(of: part, in: id, client)))
            }
            return parts
        }
    }

    /// One part's bytes, found by IMAP section (plan call 7). A section Gmail doesn't have is `permanent`.
    public func attachment(partRef: String, of message: RemoteMessage.ID) async throws -> Data {
        let client = self.client, id = message.rawValue
        return try await withGmailErrorsAsPermanent {
            guard let part = try await client.full(of: id).payload?.part(atSection: partRef) else {
                throw BackendError.permanent(underlying: GmailPartError.noSuchPart)
            }
            return try await Self.bytes(of: part, in: id, client)
        }
    }

    /// The part's decoded bytes: inline in the payload, or fetched by attachment ID.
    private static func bytes(of part: GmailMessage.Payload, in message: String, _ client: GmailClient) async throws -> Data {
        if let data = part.body?.data { return Base64URL.decode(data) ?? Data() }
        guard let attachmentID = part.body?.attachmentId else { return Data() }
        return try await client.attachment(attachmentID, of: message)
    }

    // MARK: Not yet: the write path and send (task 3.4)

    public func apply(_ action: MailAction) async throws {
        throw BackendError.permanent(underlying: CocoaError(.featureUnsupported))
    }

    public func send(_ message: OutgoingMessage) async throws -> RemoteMessage.ID {
        throw BackendError.permanent(underlying: CocoaError(.featureUnsupported))
    }

    // MARK: Full pass

    /// One page of the mailbox: 500 IDs, then each one's headers.
    private func page(of mailbox: String, history: String, pageToken: String?) async throws -> MailChangeSet {
        let list = try await client.messages(labelID: mailbox == Self.allMail ? nil : mailbox, pageToken: pageToken)
        let fetched = try await metadata(for: (list.messages ?? []).map(\.id))
        return MailChangeSet(
            upserted: fetched.map(\.incoming), removedRemoteUIDs: [],
            cursor: GmailCursor(history: history, page: list.nextPageToken).syncCursor, hasMore: list.nextPageToken != nil)
    }

    // MARK: History

    private struct History {
        var records: [GmailHistoryRecord]
        /// Where the next fetch starts.
        var latest: String
    }

    /// The changes that concern one mailbox: a message comes in when it was added to the
    /// mailbox or joined it; goes out when deleted or when it left; and is fetched again when it
    /// stays in and its read or flagged state changed.
    private func changes(in mailbox: String, since start: String) async throws -> MailChangeSet {
        let history = try await history(since: start)
        var order: [String] = []
        var isIn: [String: Bool] = [:]
        func note(_ id: String, _ membership: Bool?) {
            guard let membership else { return }
            if isIn.updateValue(membership, forKey: id) == nil { order.append(id) }
        }
        for record in history.records {
            for added in record.messagesAdded ?? [] where Self.holds(mailbox, Set(added.message.labelIds ?? [])) {
                note(added.message.id, true)
            }
            for change in Self.labelChanges(in: record) {
                note(change.id, Self.effect(of: change, in: mailbox))
            }
            for deleted in record.messagesDeleted ?? [] {
                note(deleted.message.id, false)
            }
        }
        let wanted = order.filter { isIn[$0] == true }
        let fetched = try await metadata(for: wanted)
        let found = Set(fetched.map(\.id))
        // A message gone before its headers came is gone from the mailbox too.
        let removed = order.filter { isIn[$0] == false || !found.contains($0) }
        return MailChangeSet(
            upserted: fetched.map(\.incoming), removedRemoteUIDs: removed,
            cursor: GmailCursor(history: history.latest).syncCursor, hasMore: false)
    }

    /// Every page since `start`, or the copy fetched in the last 30 s.
    private func history(since start: String) async throws -> History {
        let now = timeline.now()
        histories = histories.filter { now - $0.value.fetchedAt < Self.historyLifetime }
        if let cached = histories[start] { return cached.history }
        var history = History(records: [], latest: start)
        var pageToken: String?
        repeat {
            let page = try await client.history(since: start, pageToken: pageToken)
            history.records += page.history ?? []
            history.latest = page.historyId
            pageToken = page.nextPageToken
        } while pageToken != nil
        histories[start] = (now, history)
        return history
    }

    /// Whether a message with these labels is in the mailbox. Spam and Trash hold their own;
    /// every other mailbox lists nothing in them, as the full pass does, though Gmail keeps Sent
    /// and user labels on a message it trashes.
    private static func holds(_ mailbox: String, _ labels: Set<String>) -> Bool {
        if mailbox == "SPAM" || mailbox == "TRASH" { return labels.contains(mailbox) }
        return (mailbox == allMail || labels.contains(mailbox)) && !labels.contains("SPAM") && !labels.contains("TRASH")
    }

    /// One message's label changes in one history record, which can gain one label and lose
    /// another at once (trashing adds TRASH and removes INBOX). `after` is its labels after both.
    private struct LabelChange {
        var id: String
        var gained: Set<String>
        var lost: Set<String>
        var after: Set<String>

        var before: Set<String> { after.subtracting(gained).union(lost) }
    }

    private static func labelChanges(in record: GmailHistoryRecord) -> [LabelChange] {
        var changes: [LabelChange] = []
        func merge(_ message: GmailHistoryRecord.Message, gained: [String], lost: [String]) {
            let after = Set(message.labelIds ?? [])
            if let index = changes.firstIndex(where: { $0.id == message.id }) {
                changes[index].gained.formUnion(gained)
                changes[index].lost.formUnion(lost)
                changes[index].after = after
            } else {
                changes.append(LabelChange(id: message.id, gained: Set(gained), lost: Set(lost), after: after))
            }
        }
        for change in record.labelsAdded ?? [] { merge(change.message, gained: change.labelIds, lost: []) }
        for change in record.labelsRemoved ?? [] { merge(change.message, gained: [], lost: change.labelIds) }
        return changes
    }

    /// What a label change means to a mailbox: in, out, or nothing it shows.
    private static func effect(of change: LabelChange, in mailbox: String) -> Bool? {
        let was = holds(mailbox, change.before), now = holds(mailbox, change.after)
        if was != now { return now }
        if now, !change.gained.union(change.lost).isDisjoint(with: ["UNREAD", "STARRED"]) { return true }
        return nil
    }

    // MARK: Headers

    /// Each message's headers, in the order asked, with at most 8 requests in flight. A message
    /// deleted since it was listed is left out.
    private func metadata(for ids: [String]) async throws -> [GmailMessage] {
        let client = self.client
        return try await withThrowingTaskGroup(of: (Int, GmailMessage?).self) { group in
            var results = [GmailMessage?](repeating: nil, count: ids.count)
            for (index, id) in ids.enumerated() {
                if index >= Self.requestsInFlight, let finished = try await group.next() { results[finished.0] = finished.1 }
                group.addTask {
                    do { return (index, try await client.metadata(of: id)) }
                    catch GmailError.notFound { return (index, nil) }
                }
            }
            for try await (done, message) in group { results[done] = message }
            return results.compactMap { $0 }
        }
    }

    /// `GmailError` is the client leaving the call to its caller. Past here it is the engine's
    /// `permanent`, which skips the mailbox for this pass.
    private func withGmailErrorsAsPermanent<T>(_ work: () async throws -> T) async throws -> T {
        do { return try await work() } catch let error as GmailError { throw BackendError.permanent(underlying: error) }
    }
}

/// Where a mailbox's sync stands (plan call 4): `{"history":"<id>"}`, plus `"page":"<token>"`
/// while a full pass is under way.
private struct GmailCursor: Codable {
    var history: String
    var page: String?

    init(history: String, page: String? = nil) {
        self.history = history
        self.page = page
    }

    init?(_ cursor: SyncCursor) {
        guard let decoded = try? JSONDecoder().decode(Self.self, from: Data(cursor.rawValue.utf8)) else { return nil }
        self = decoded
    }

    var syncCursor: SyncCursor {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        // Two strings always encode; an empty cursor would only mean a full pass.
        return SyncCursor(rawValue: String(decoding: (try? encoder.encode(self)) ?? Data(), as: UTF8.self))
    }
}
