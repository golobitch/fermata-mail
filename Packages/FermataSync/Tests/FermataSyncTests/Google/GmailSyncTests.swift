import FermataCore
import Foundation
import Synchronization
import Testing

@testable import FermataSync

/// Task 3.3a: the Gmail read path against recorded JSON, then the engine on top of it. The
/// pacer sleeps on the test's clock, so a test that spends over 200 units without moving it
/// would wait for ever: the time limit turns that into a failure.
@Suite(.timeLimit(.minutes(1))) struct GmailSyncTests {
    static let api = "/gmail/v1/users/me"
    static let now = Date(timeIntervalSince1970: 1_800_000_000)
    static let inbox = RemoteMailbox.ID(rawValue: "INBOX")
    static let allMail = RemoteMailbox.ID(rawValue: "ALL")
    static let fromHistory1001 = SyncCursor(rawValue: #"{"history":"1001"}"#)

    let store: MailStore
    let account: Account

    init() throws {
        store = MailStore(try AppDatabase.inMemory())
        account = Account(id: UUID(), provider: .google, serviceName: "Google Workspace", displayName: "Work",
                          address: "ana@example.test", colorHex: "#4285F4", syncsMail: true, syncsCalendar: false)
        try store.save(account)
    }

    /// A first sync's answers: the Inbox in two pages, m6 also in Projects, all six in All Mail,
    /// every other mailbox empty, and history from 1001 in two pages.
    static func stub() -> StubTransport {
        var routes: [String: StubTransport.Reply] = [
            "POST /token": .fixture("token-refresh"),
            "GET \(api)/profile": .fixture("profile"),
            "GET \(api)/labels": .fixture("labels"),
            "GET \(api)/messages": .fixture("messages-empty"),
            "GET \(api)/messages?labelIds=INBOX": .fixture("messages-inbox-1"),
            "GET \(api)/messages?labelIds=INBOX&pageToken=page-2": .fixture("messages-inbox-2"),
            "GET \(api)/messages?labelIds=Label_1": .fixture("messages-projects"),
            "GET \(api)/messages?includeSpamTrash=false": .fixture("messages-all"),
            "GET \(api)/history?startHistoryId=1001": .fixture("history-1"),
            "GET \(api)/history?startHistoryId=1001&pageToken=history-2": .fixture("history-2"),
        ]
        for n in 1...6 { routes["GET \(api)/messages/m\(n)"] = .fixture("message-m\(n)") }
        return StubTransport(routes)
    }

    /// A token refreshed once on a fixed clock, so it never expires during a test.
    static func tokens(_ stub: StubTransport) -> GoogleTokens {
        GoogleTokens(client: GoogleOAuthClient(clientID: "123456-abc.apps.googleusercontent.com", transport: stub),
                     refreshToken: { "1//test-refresh" }, now: { now })
    }

    func backend(_ stub: StubTransport, transport: (any HTTPTransport)? = nil, clock: ManualClock = ManualClock()) -> GmailBackend {
        GmailBackend(accountID: account.id, tokens: Self.tokens(stub), transport: transport ?? stub, clock: clock)
    }

    static func mailbox(_ id: String, _ name: String, _ role: Mailbox.Role?) -> RemoteMailbox {
        RemoteMailbox(id: RemoteMailbox.ID(rawValue: id), name: name, role: role)
    }

    static func fields(_ cursor: SyncCursor) throws -> [String: String] {
        try JSONDecoder().decode([String: String].self, from: Data(cursor.rawValue.utf8))
    }

    static func value(_ name: String, in request: URLRequest) -> String? {
        StubTransport.query(request).first { $0.name == name }?.value
    }

    func caught(_ body: () async throws -> some Any) async -> (any Error)? {
        do { _ = try await body(); return nil } catch { return error }
    }

    // MARK: Mailboxes

    @Test func labelsBecomeMailboxesWithRoles() async throws {
        let mailboxes = try await backend(Self.stub()).listMailboxes()

        #expect(mailboxes == [
            Self.mailbox("INBOX", "Inbox", .inbox),
            Self.mailbox("SENT", "Sent", .sent),
            Self.mailbox("DRAFT", "Drafts", .drafts),
            Self.mailbox("Label_1", "Projects", nil),
            Self.mailbox("Label_2", "Receipts", nil),
            Self.mailbox("SPAM", "Spam", .junk),
            Self.mailbox("TRASH", "Trash", .trash),
            Self.mailbox("ALL", "All Mail", .archive),
        ])
        let hidden = ["UNREAD", "STARRED", "IMPORTANT", "CHAT"]
        #expect(!mailboxes.contains { hidden.contains($0.id.rawValue) || $0.id.rawValue.hasPrefix("CATEGORY_") })
    }

    // MARK: Full pass

    @Test func fullPassPagesWithHistoryIDFromBeforeTheFirstPage() async throws {
        let stub = Self.stub()
        let backend = backend(stub)

        let first = try await backend.fetchChanges(in: Self.inbox, since: nil)
        #expect(first.upserted.map(\.remoteUID) == ["m1", "m2", "m3"])
        #expect(first.hasMore)
        #expect(try Self.fields(first.cursor) == ["history": "1001", "page": "page-2"])

        let last = try await backend.fetchChanges(in: Self.inbox, since: first.cursor)
        #expect(last.upserted.map(\.remoteUID) == ["m4", "m5", "m6"])
        #expect(!last.hasMore)
        #expect(try Self.fields(last.cursor) == ["history": "1001"])

        let gmail = stub.requests.compactMap(\.url).filter { $0.host == "gmail.googleapis.com" }.map(\.path)
        let profile = try #require(gmail.firstIndex(of: "\(Self.api)/profile"))
        let firstList = try #require(gmail.firstIndex(of: "\(Self.api)/messages"))
        #expect(profile < firstList, "the history ID is read before the first page")
        #expect(stub.requests(to: "GET \(Self.api)/profile").count == 1)
        let lists = stub.requests(to: "GET \(Self.api)/messages")
        #expect(lists.map { Self.value("maxResults", in: $0) } == ["500", "500"])
        #expect(lists.map { Self.value("pageToken", in: $0) } == [nil, "page-2"])
    }

    @Test func metadataBecomesIncomingMessage() async throws {
        let stub = Self.stub()
        let backend = backend(stub)
        let page = try await backend.fetchChanges(in: Self.inbox, since: nil)

        let m1 = try #require(page.upserted.first { $0.remoteUID == "m1" })
        #expect(m1.messageIDHeader == "<m1@example.test>")
        #expect(m1.providerThreadID == "t1")
        #expect(m1.from == EmailAddress(name: "Ana Novak", address: "ana@example.test"))
        #expect(m1.to == [EmailAddress(name: "Bo Kranjc", address: "bo@example.test"), EmailAddress(name: nil, address: "team@example.test")])
        #expect(m1.cc == [EmailAddress(name: "Cene, Dora", address: "dora@example.test")])
        #expect(m1.replyTo == [EmailAddress(name: "Team news", address: "news@example.test")])
        #expect(m1.subject == "Agenda für Donnerstag")
        #expect(m1.inReplyTo == "<m0@example.test>")
        #expect(m1.references == ["<root@example.test>", "<m0@example.test>"])
        #expect(m1.date == Date(timeIntervalSince1970: 1_796_000_000), "internalDate, not the Date header")
        #expect(m1.isRead, "no UNREAD label")
        #expect(m1.isFlagged, "STARRED")
        #expect(m1.listUnsubscribe == "<https://example.test/unsubscribe/1>, <mailto:leave@example.test>")
        #expect(m1.listUnsubscribePost == "List-Unsubscribe=One-Click")
        #expect(m1.listID == "Team news <news.example.test>")
        #expect(m1.authentication == .pass)
        #expect(m1.snippet == "Ana's notes & the \"draft\" agenda for Thursday")
        let m2 = try #require(page.upserted.first { $0.remoteUID == "m2" })
        #expect(!m2.isRead && !m2.isFlagged)

        let get = try #require(stub.requests(to: "GET \(Self.api)/messages/m1").first)
        #expect(Self.value("format", in: get) == "metadata")
        #expect(StubTransport.query(get).filter { $0.name == "metadataHeaders" }.compactMap(\.value) == [
            "From", "To", "Cc", "Reply-To", "Subject", "Date", "Message-ID", "In-Reply-To", "References",
            "List-Unsubscribe", "List-Unsubscribe-Post", "List-Id", "Authentication-Results",
        ])
        #expect(get.value(forHTTPHeaderField: "Authorization") == "Bearer ya29.test-refreshed")

        // Plan call 3: no Message-ID header.
        let projects = try await backend.fetchChanges(in: RemoteMailbox.ID(rawValue: "Label_1"), since: nil)
        #expect(projects.upserted.map(\.messageIDHeader) == ["<gmail.m6@fermata.invalid>"])
    }

    // MARK: History

    @Test func historyGivesEachMailboxItsChanges() async throws {
        let stub = Self.stub()
        stub.route("GET \(Self.api)/messages/m2", to: .fixture("message-m2-starred"))
        let clock = ManualClock()
        let backend = backend(stub, clock: clock)

        let inbox = try await backend.fetchChanges(in: Self.inbox, since: Self.fromHistory1001)
        let all = try await backend.fetchChanges(in: Self.allMail, since: Self.fromHistory1001)

        #expect(Set(inbox.removedRemoteUIDs) == ["m1", "m4", "m5"], "archived, trashed, deleted")
        #expect(Set(all.removedRemoteUIDs) == ["m4", "m5"], "an archived message stays in All Mail")
        for changes in [inbox, all] {
            #expect(changes.upserted.map(\.remoteUID) == ["m2"])
            #expect(changes.upserted.first?.isFlagged == true, "starred")
            #expect(!changes.hasMore)
            #expect(try Self.fields(changes.cursor) == ["history": "1010"])
        }
        #expect(stub.requests(to: "GET \(Self.api)/history").count == 2, "one fetch, both pages, serves both mailboxes")
        #expect(stub.requests(to: "GET \(Self.api)/messages/m3").isEmpty, "a label no mailbox shows changes nothing")

        clock.advance(by: .seconds(30))
        _ = try await backend.fetchChanges(in: Self.inbox, since: Self.fromHistory1001)
        #expect(stub.requests(to: "GET \(Self.api)/history").count == 4, "kept for 30 s")
    }

    /// Gmail keeps Sent and user labels on a message it trashes, but no label but Trash lists it.
    @Test func trashedMessageLeavesEveryLabelUntilRestored() async throws {
        let stub = Self.stub()
        stub.route("GET \(Self.api)/history?startHistoryId=1010", to: .fixture("history-trash"))
        stub.route("GET \(Self.api)/history?startHistoryId=1012", to: .fixture("history-untrash"))
        stub.route("GET \(Self.api)/messages/m7", to: .fixture("message-m7"))
        let backend = backend(stub)
        let trashed = SyncCursor(rawValue: #"{"history":"1010"}"#)
        let restored = SyncCursor(rawValue: #"{"history":"1012"}"#)

        for label in ["SENT", "Label_1"] {
            let mailbox = RemoteMailbox.ID(rawValue: label)
            let out = try await backend.fetchChanges(in: mailbox, since: trashed)
            #expect(out.removedRemoteUIDs == ["m7"], "trashed: out of \(label)")
            #expect(out.upserted.isEmpty)
            let back = try await backend.fetchChanges(in: mailbox, since: restored)
            #expect(back.upserted.map(\.remoteUID) == ["m7"], "restored: back in \(label)")
            #expect(back.removedRemoteUIDs.isEmpty)
        }
        let trash = RemoteMailbox.ID(rawValue: "TRASH")
        #expect(try await backend.fetchChanges(in: trash, since: trashed).upserted.map(\.remoteUID) == ["m7"])
        #expect(try await backend.fetchChanges(in: trash, since: restored).removedRemoteUIDs == ["m7"])
    }

    /// RF-2
    @Test func oldHistoryIDIsCursorInvalid() async {
        let stub = Self.stub()
        stub.route("GET \(Self.api)/history?startHistoryId=1001", to: .fixture("history-not-found", status: 404))

        let error = await caught { try await backend(stub).fetchChanges(in: Self.inbox, since: Self.fromHistory1001) }

        guard case BackendError.cursorInvalid? = error else { Issue.record("got \(String(describing: error))"); return }
    }

    /// RF3-4
    @Test func expiredPageTokenIsCursorInvalid() async {
        let stub = Self.stub()
        stub.route("GET \(Self.api)/messages?labelIds=INBOX&pageToken=page-2", to: .fixture("invalid-page-token", status: 400))
        let midPass = SyncCursor(rawValue: #"{"history":"1001","page":"page-2"}"#)

        let error = await caught { try await backend(stub).fetchChanges(in: Self.inbox, since: midPass) }

        guard case BackendError.cursorInvalid? = error else { Issue.record("got \(String(describing: error))"); return }
        // Without a page token, a 400 is the request's fault, not the cursor's.
        stub.route("GET \(Self.api)/messages?labelIds=INBOX", to: .fixture("invalid-page-token", status: 400))
        let first = await caught { try await backend(stub).fetchChanges(in: Self.inbox, since: nil) }
        guard case BackendError.permanent? = first else { Issue.record("got \(String(describing: first))"); return }
    }

    /// RF3-4
    @Test func rateLimitCarriesRetryAfter() async {
        let stub = Self.stub()
        stub.route("GET \(Self.api)/labels", to: .fixture("rate-limited", status: 429, headers: ["Retry-After": "7"]))

        let error = await caught { try await backend(stub).listMailboxes() }

        guard case BackendError.rateLimited(let retryAfter)? = error else { Issue.record("got \(String(describing: error))"); return }
        #expect(retryAfter == .seconds(7))
        // A 403 for the user's rate, with no Retry-After, waits 30 s.
        let userRate = #"{"error":{"code":403,"errors":[{"domain":"usageLimits","reason":"userRateLimitExceeded"}]}}"#
        stub.route("GET \(Self.api)/labels", to: .inline(status: 403, body: userRate))
        let forbidden = await caught { try await backend(stub).listMailboxes() }
        guard case BackendError.rateLimited(let wait)? = forbidden else { Issue.record("got \(String(describing: forbidden))"); return }
        #expect(wait == .seconds(30))
    }

    /// A 401 refreshes the token and tries once more; a second 401, or a grant that lost its
    /// permissions, needs signing in (RF-3).
    @Test func unauthorizedRetriesOnceThenNeedsSignIn() async {
        let stub = Self.stub()
        stub.route("GET \(Self.api)/labels", to: .inline(status: 401, body: #"{"error":{"code":401}}"#))

        let error = await caught { try await backend(stub).listMailboxes() }

        guard case BackendError.needsSignIn? = error else { Issue.record("got \(String(describing: error))"); return }
        #expect(stub.requests(to: "GET \(Self.api)/labels").count == 2)
        #expect(stub.requests(to: "POST /token").count == 2, "the token was refreshed for the retry")
        for request in stub.requests {
            #expect(!(request.url?.absoluteString.contains("ya29") ?? false), "no token in a URL")
        }

        let scopes = #"{"error":{"code":403,"errors":[{"domain":"global","reason":"insufficientPermissions"}]}}"#
        stub.route("GET \(Self.api)/labels", to: .inline(status: 403, body: scopes))
        let forbidden = await caught { try await backend(stub).listMailboxes() }
        guard case BackendError.needsSignIn? = forbidden else { Issue.record("got \(String(describing: forbidden))"); return }
    }

    // MARK: Quota (plan call 6)

    @Test func pacerKeepsUnder200UnitsASecond() async throws {
        let stub = Self.stub()
        let ids = (1...60).map { "q\($0)" }
        let list = ids.map { #"{"id":"\#($0)","threadId":"t-\#($0)"}"# }.joined(separator: ",")
        stub.route("GET \(Self.api)/messages?labelIds=Label_2", to: .inline(status: 200, body: #"{"messages":[\#(list)]}"#))
        for id in ids {
            let metadata = #"{"id":"\#(id)","threadId":"t-\#(id)","labelIds":["Label_2"],"snippet":"","internalDate":"1796000000000","payload":{"headers":[{"name":"Message-ID","value":"<\#(id)@example.test>"}]}}"#
            stub.route("GET \(Self.api)/messages/\(id)", to: .inline(status: 200, body: metadata))
        }
        let clock = ManualClock()
        let timed = TimedTransport(stub, clock: clock)
        let backend = backend(stub, transport: timed, clock: clock)

        let pass = Task { try await backend.fetchChanges(in: RemoteMailbox.ID(rawValue: "Label_2"), since: nil) }
        #expect(try await eventually("waiting for the quota") { clock.hasSleeper(endingIn: .seconds(1)) })
        clock.advance(by: .seconds(1))
        let changes = try await pass.value

        #expect(changes.upserted.count == 60)
        let started = timed.started
        let metadata = started.filter { $0.path.hasPrefix("\(Self.api)/messages/") }
        #expect(metadata.count == 60)
        #expect(metadata.map(\.at).max() ?? .zero >= .seconds(1), "300 units take at least a second")
        for window in started {
            let units = started.filter { $0.at >= window.at && $0.at < window.at + .seconds(1) }.reduce(0) { $0 + Self.cost($1.path) }
            #expect(units <= 200, "\(units) units start in the second from \(window.at)")
        }
    }

    /// Google's published cost of each call this test makes.
    static func cost(_ path: String) -> Int {
        switch path {
        case "\(api)/profile", "\(api)/labels": 1
        case "\(api)/history": 2
        default: path.hasPrefix("\(api)/messages") ? 5 : 0
        }
    }

    // MARK: The engine on top

    func worker(_ backend: GmailBackend) -> AccountWorker {
        AccountWorker(accountID: account.id, backend: backend, store: store, parseBody: { _ in
            ParsedBody(plainText: nil, sanitizedHTML: nil, snippet: "", attachments: [])
        }, clock: ManualClock(), pollInterval: .seconds(300))
    }

    func messages(in name: String) throws -> [Message] {
        let snapshot = try store.snapshot()
        let mailbox = try #require(snapshot.mailboxes.first { $0.name == name && $0.accountID == account.id })
        return snapshot.messages.filter { $0.mailboxIDs.contains(mailbox.id) }
    }

    /// RF-2
    @Test func historyResetResyncsWithoutDuplicates() async throws {
        let stub = Self.stub()
        let clock = ManualClock()
        let backend = backend(stub, clock: clock)
        let worker = worker(backend)
        try await worker.runPass()
        let before = Dictionary(uniqueKeysWithValues: try store.snapshot().messages.map { ($0.messageIDHeader, $0.id) })
        #expect(before.count == 6)
        let snooze = Snooze(id: UUID(), accountID: account.id, messageIDHeader: "<m2@example.test>", until: Self.now, modifiedAt: Self.now)
        try store.save(snooze)
        stub.route("GET \(Self.api)/history?startHistoryId=1001", to: .fixture("history-not-found", status: 404))
        clock.advance(by: backend.pollInterval)  // the next poll
        let mailboxes = try store.snapshot().mailboxes.filter { $0.accountID == account.id }
        let profiles = stub.requests(to: "GET \(Self.api)/profile").count
        func inboxFirstPages() -> Int {
            stub.requests(to: "GET \(Self.api)/messages?labelIds=INBOX").filter { Self.value("pageToken", in: $0) == nil }.count
        }
        let firstPages = inboxFirstPages()

        try await worker.runPass()

        // Each mailbox's history answered 404, and each one ran a full pass from a new history ID.
        #expect(stub.requests(to: "GET \(Self.api)/history").count == mailboxes.count)
        #expect(stub.requests(to: "GET \(Self.api)/profile").count == profiles + mailboxes.count)
        #expect(inboxFirstPages() == firstPages + 1, "the Inbox listed from page 1 again")
        #expect(try store.accounts().first { $0.id == account.id }?.syncStatus == .ok)
        for mailbox in mailboxes {
            #expect(try store.syncPosition(account: account.id, mailbox: mailbox.id).fullPassGeneration == nil, "\(mailbox.name) finished")
        }
        let after = try store.snapshot().messages
        #expect(after.count == 6)
        for message in after {
            #expect(before[message.messageIDHeader] == message.id, "\(message.messageIDHeader) kept its row")
        }
        #expect(try messages(in: "Inbox").count == 6)
        #expect(try store.snapshot().snoozes == [snooze])
    }

    /// One message's `format=metadata` answer, with Fermata's draft's Message-ID.
    static func draftHeaders(_ id: String, labels: [String]) -> StubTransport.Reply {
        let labelList = labels.map { #""\#($0)""# }.joined(separator: ",")
        return .inline(status: 200, body: #"""
            {"id":"\#(id)","threadId":"t9","labelIds":[\#(labelList)],"snippet":"","internalDate":"1796000000000","payload":{"headers":[
              {"name":"From","value":"ana@example.test"},{"name":"To","value":"bo@example.test"},{"name":"Subject","value":"Plans"},
              {"name":"Message-ID","value":"<draft-1@example.test>"}]}}
            """#)
    }

    /// Phase 3 final review C1: a draft that reached Gmail (in Drafts and All Mail), then sent
    /// from Fermata. History adds the sent message and deletes the draft; the draft's row
    /// becomes the sent message, once, in Sent and All Mail.
    @Test func sentDraftIsOneMessage() async throws {
        let draftList = StubTransport.Reply.inline(status: 200, body: #"{"messages":[{"id":"dm1","threadId":"t9"}]}"#)
        let stub = StubTransport([
            "POST /token": .fixture("token-refresh"),
            "GET \(Self.api)/profile": .fixture("profile"),
            "GET \(Self.api)/labels": .fixture("labels"),
            "GET \(Self.api)/messages": .fixture("messages-empty"),
            "GET \(Self.api)/messages?labelIds=DRAFT": draftList,
            "GET \(Self.api)/messages?includeSpamTrash=false": draftList,
            "GET \(Self.api)/messages/dm1": Self.draftHeaders("dm1", labels: ["DRAFT"]),
            "GET \(Self.api)/messages/sm1": Self.draftHeaders("sm1", labels: ["SENT"]),
            "GET \(Self.api)/history?startHistoryId=1001": .inline(status: 200, body: #"""
                {"history":[
                  {"id":"1002","messages":[{"id":"sm1","threadId":"t9"}],
                   "messagesAdded":[{"message":{"id":"sm1","threadId":"t9","labelIds":["SENT"]}}]},
                  {"id":"1003","messages":[{"id":"dm1","threadId":"t9"}],
                   "messagesDeleted":[{"message":{"id":"dm1","threadId":"t9"}}]}
                ],"historyId":"1004"}
                """#),
        ])
        let clock = ManualClock()
        let backend = backend(stub, clock: clock)
        let worker = worker(backend)
        try await worker.runPass()
        let draft = try #require(try store.snapshot().messages.first)
        #expect(try store.snapshot().messages.count == 1)
        #expect(Set(try messages(in: "Drafts").map(\.id) + messages(in: "All Mail").map(\.id)) == [draft.id])
        let snooze = Snooze(id: UUID(), accountID: account.id, messageIDHeader: "<draft-1@example.test>", until: Self.now, modifiedAt: Self.now)
        try store.save(snooze)
        clock.advance(by: backend.pollInterval)  // the next poll

        try await worker.runPass()

        let snapshot = try store.snapshot()
        #expect(snapshot.messages.map(\.id) == [draft.id], "one message, the draft's row")
        let mailboxes = Set(snapshot.mailboxes.filter { snapshot.messages.first?.mailboxIDs.contains($0.id) == true }.map(\.name))
        #expect(mailboxes == ["Sent", "All Mail"])
        #expect(snapshot.snoozes == [snooze])
    }

    /// RF3-5
    @Test func messageWithoutMessageIDInTwoLabelsIsOneMessage() async throws {
        try await worker(backend(Self.stub())).runPass()

        let snapshot = try store.snapshot()
        let copies = snapshot.messages.filter { $0.messageIDHeader == "<gmail.m6@fermata.invalid>" }
        #expect(copies.count == 1)
        let mailboxes = Set(snapshot.mailboxes.filter { copies.first?.mailboxIDs.contains($0.id) == true }.map(\.name))
        #expect(mailboxes == ["Inbox", "Projects", "All Mail"])
        #expect(snapshot.messages.count == 6)
    }

    /// RF3-4
    @Test func firstSyncResumesAfterTheLastFinishedPage() async throws {
        let stub = Self.stub()
        let pageTwo = "GET \(Self.api)/messages?labelIds=INBOX&pageToken=page-2"
        stub.route(pageTwo, to: .inline(status: 503, body: #"{"error":{"code":503,"message":"Backend Error"}}"#))
        let worker = worker(backend(stub))

        await #expect(throws: BackendError.self) { try await worker.runPass() }
        #expect(try messages(in: "Inbox").count == 3)
        stub.route(pageTwo, to: .fixture("messages-inbox-2"))
        let asked = stub.requests(to: "GET \(Self.api)/messages?labelIds=INBOX").count

        try await worker.runPass()

        let resumed = stub.requests(to: "GET \(Self.api)/messages?labelIds=INBOX").dropFirst(asked)
        #expect(resumed.map { Self.value("pageToken", in: $0) } == ["page-2"], "page 2 with the stored token, not page 1")
        #expect(try messages(in: "Inbox").count == 6)
        #expect(try store.snapshot().messages.count == 6)
    }
}

/// Records when, on the test's clock, each request started, then lets the stub answer.
private final class TimedTransport: HTTPTransport, Sendable {
    struct Start: Sendable {
        var path: String
        var at: Duration
    }

    private let stub: StubTransport
    private let clock: ManualClock
    private let log = Mutex<[Start]>([])

    init(_ stub: StubTransport, clock: ManualClock) {
        self.stub = stub
        self.clock = clock
    }

    var started: [Start] { log.withLock { $0 } }

    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        log.withLock { $0.append(Start(path: request.url?.path ?? "", at: clock.now.offset)) }
        return try await stub.send(request)
    }
}
