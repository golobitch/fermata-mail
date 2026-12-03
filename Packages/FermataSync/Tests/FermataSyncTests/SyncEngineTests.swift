import FermataCore
import Foundation
import Testing
@testable import FermataSync

/// Task 1.6: the read side of the sync engine, against a scripted backend and an in-memory store.
struct SyncEngineTests {
    static let now = Date(timeIntervalSince1970: 1_796_000_000)

    let store: MailStore
    let account: Account

    init() throws {
        store = MailStore(try AppDatabase.inMemory())
        account = Self.account("Personal")
        try store.save(account)
    }

    static func account(_ name: String) -> Account {
        Account(id: UUID(), provider: .iCloud, serviceName: "iCloud", displayName: name,
                address: "\(name.lowercased())@example.test", colorHex: "#F09A1A", syncsMail: true, syncsCalendar: false)
    }

    static func mail(_ uid: String, header: String?, daysAgo: Double = 0, subject: String = "Hello") -> IncomingMessage {
        IncomingMessage(
            remoteUID: uid, messageIDHeader: header, inReplyTo: nil, references: [], providerThreadID: nil,
            from: EmailAddress(name: "Ana Novak", address: "ana@example.test"), to: [], cc: [], subject: subject,
            snippet: "", date: now.addingTimeInterval(-daysAgo * 86_400), isRead: false, isFlagged: false,
            listUnsubscribe: nil, listUnsubscribePost: nil, listID: nil, authentication: nil)
    }

    static func batch(_ messages: [IncomingMessage], removed: [String] = [], cursor: String, more: Bool = false)
        -> Result<MailChangeSet, BackendError>
    {
        .success(MailChangeSet(upserted: messages, removedRemoteUIDs: removed, cursor: SyncCursor(rawValue: cursor), hasMore: more))
    }

    static let parse: BodyParser = { raw in
        ParsedBody(plainText: String(decoding: raw.bytes, as: UTF8.self), sanitizedHTML: nil, snippet: "snippet", attachments: [])
    }

    func worker(_ backend: FakeMailBackend, for account: Account? = nil, clock: ManualClock = ManualClock()) -> AccountWorker {
        AccountWorker(accountID: (account ?? self.account).id, backend: backend, store: store, parseBody: Self.parse,
                      clock: clock, pollInterval: .seconds(300))
    }

    func mailbox(_ name: String) throws -> Mailbox {
        try #require(try store.snapshot().mailboxes.first { $0.name == name && $0.accountID == account.id })
    }

    func messages(in name: String) throws -> [Message] {
        let id = try mailbox(name).id
        return try store.snapshot().messages.filter { $0.mailboxIDs.contains(id) }
    }

    // MARK: Header sync

    @Test func firstSyncReachesAKnownStoreState() async throws {
        let backend = FakeMailBackend(accountID: account.id, mailboxes: ["INBOX", "Archive"])
        await backend.script("INBOX",
            Self.batch([Self.mail("i1", header: "<i1>"), Self.mail("i2", header: "<i2>")], cursor: "i-a", more: true),
            Self.batch([Self.mail("i3", header: "<i3>"), Self.mail("i4", header: "<i4>")], cursor: "i-b", more: true),
            Self.batch([Self.mail("i5", header: "<i5>")], cursor: "i-c"))
        await backend.script("Archive",
            Self.batch([Self.mail("a1", header: "<a1>"), Self.mail("a2", header: "<a2>")], cursor: "a-a", more: true),
            Self.batch([Self.mail("a3", header: "<a3>"), Self.mail("a4", header: "<a4>")], cursor: "a-b", more: true),
            Self.batch([Self.mail("a5", header: "<a5>")], cursor: "a-c"))

        try await worker(backend).runPass()

        #expect(try messages(in: "INBOX").count == 5)
        #expect(try messages(in: "Archive").count == 5)
        #expect(await backend.fetchCalls.map(\.cursor) == [nil, "i-a", "i-b", nil, "a-a", "a-b"])
        let inbox = try mailbox("INBOX")
        #expect(try store.syncPosition(account: account.id, mailbox: inbox.id) == SyncPosition(cursor: "i-c", fullPassGeneration: nil))
        #expect(try store.accounts().first?.syncStatus == .ok)
    }

    /// RF1-1: an interrupted first sync resumes from the last batch it saved.
    @Test func interruptedFirstSyncResumesWithoutDuplicates() async throws {
        let backend = FakeMailBackend(accountID: account.id, mailboxes: ["INBOX"])
        await backend.script("INBOX",
            Self.batch([Self.mail("1", header: "<1>"), Self.mail("2", header: "<2>")], cursor: "c1", more: true),
            Self.batch([Self.mail("3", header: "<3>"), Self.mail("4", header: "<4>")], cursor: "c2", more: true),
            .failure(.transient(underlying: URLError(.networkConnectionLost))),
            Self.batch([Self.mail("5", header: "<5>")], cursor: "c3"))
        let worker = worker(backend)

        await #expect(throws: BackendError.self) { try await worker.runPass() }
        #expect(try messages(in: "INBOX").count == 4)
        try await worker.runPass()

        #expect(await backend.fetchCalls.map(\.cursor).last == "c2")
        let headers = try messages(in: "INBOX").map(\.messageIDHeader).sorted()
        #expect(headers == ["<1>", "<2>", "<3>", "<4>", "<5>"])
    }

    /// RF-2: a cursor reset rebuilds the mailbox; messages keep their rows and snoozes survive.
    @Test func cursorResetRebuildsTheMailboxKeepingRowsAndSnoozes() async throws {
        let backend = FakeMailBackend(accountID: account.id, mailboxes: ["INBOX"])
        await backend.script("INBOX",
            Self.batch([Self.mail("1-1", header: "<a>"), Self.mail("1-2", header: "<b>"), Self.mail("1-3", header: "<c>")], cursor: "c1"),
            .failure(.cursorInvalid),
            Self.batch([Self.mail("2-1", header: "<a>")], cursor: "d1", more: true),
            Self.batch([Self.mail("2-2", header: "<b>")], cursor: "d2"))
        let worker = worker(backend)
        try await worker.runPass()
        let before = Dictionary(uniqueKeysWithValues: try messages(in: "INBOX").map { ($0.messageIDHeader, $0.id) })
        let snooze = Snooze(id: UUID(), accountID: account.id, messageIDHeader: "<b>", until: Self.now, modifiedAt: Self.now)
        try store.save(snooze)

        try await worker.runPass()

        let after = try messages(in: "INBOX")
        #expect(after.count == 2)
        for message in after {
            #expect(before[message.messageIDHeader] == message.id, "\(message.messageIDHeader) kept its row")
        }
        #expect(try store.snapshot().messages.count == 2)
        #expect(try store.snapshot().snoozes == [snooze])
        #expect(await backend.fetchCalls.map(\.cursor) == [nil, "c1", nil, "d1"])
    }

    /// RF1-3: a message moved on another device keeps its row.
    @Test func messageMovedElsewhereKeepsItsRow() async throws {
        let backend = FakeMailBackend(accountID: account.id, mailboxes: ["INBOX", "Archive"])
        await backend.script("INBOX", Self.batch([Self.mail("i-1", header: "<moved>")], cursor: "c1"),
                             Self.batch([], removed: ["i-1"], cursor: "c2"))
        await backend.script("Archive", Self.batch([], cursor: "a1"),
                             Self.batch([Self.mail("a-7", header: "<moved>")], cursor: "a2"))
        let worker = worker(backend)
        try await worker.runPass()
        let id = try #require(try messages(in: "INBOX").first).id
        try store.save(Self.snooze("<moved>", account: account))

        try await worker.runPass()

        let all = try store.snapshot().messages
        #expect(all.map(\.id) == [id])
        #expect(all.first?.mailboxIDs == [try mailbox("Archive").id])
        #expect(try store.snapshot().snoozes.map(\.messageIDHeader) == [all.first?.messageIDHeader], "its snooze is kept (task 2.0e)")
    }

    static func snooze(_ header: String, account: Account) -> Snooze {
        Snooze(id: UUID(), accountID: account.id, messageIDHeader: header, until: now.addingTimeInterval(3_600), modifiedAt: now)
    }

    /// RF1-3: the same message in two mailboxes is one row with two memberships.
    @Test func copyInTwoMailboxesIsOneMessage() async throws {
        let backend = FakeMailBackend(accountID: account.id, mailboxes: ["INBOX", "Archive"])
        await backend.script("INBOX", Self.batch([Self.mail("i-1", header: "<copy>")], cursor: "c1"))
        await backend.script("Archive", Self.batch([Self.mail("a-1", header: "<copy>")], cursor: "a1"))
        try store.save(Self.snooze("<copy>", account: account))

        try await worker(backend).runPass()

        let all = try store.snapshot().messages
        #expect(all.count == 1)
        #expect(Set(all.first?.mailboxIDs ?? []) == [try mailbox("INBOX").id, try mailbox("Archive").id])
        #expect(try store.snapshot().snoozes.map(\.messageIDHeader) == [all.first?.messageIDHeader], "its snooze is kept (task 2.0e)")
    }

    @Test func messagesWithoutMessageIDStayDistinct() async throws {
        let backend = FakeMailBackend(accountID: account.id, mailboxes: ["INBOX"])
        await backend.script("INBOX", Self.batch([Self.mail("i-1", header: nil), Self.mail("i-2", header: nil)], cursor: "c1"))

        try await worker(backend).runPass()

        #expect(try store.snapshot().messages.count == 2)
    }

    // MARK: Bodies

    @Test func bodiesDownloadNewestFirstAfterHeaders() async throws {
        let backend = FakeMailBackend(accountID: account.id, mailboxes: ["INBOX"])
        await backend.script("INBOX", Self.batch([
            Self.mail("old", header: "<old>", daysAgo: 3), Self.mail("new", header: "<new>", daysAgo: 1),
            Self.mail("mid", header: "<mid>", daysAgo: 2),
        ], cursor: "c1"))

        try await worker(backend).runPass()

        #expect(await backend.bodyCalls == ["new", "mid", "old"])
        let snapshot = try store.snapshot()
        #expect(snapshot.bodiedMessageIDs.count == 3)
        #expect(snapshot.messages.allSatisfy { $0.snippet == "snippet" })
    }

    @Test func bodyDownloadResumesWhereItStopped() async throws {
        let backend = FakeMailBackend(accountID: account.id, mailboxes: ["INBOX"])
        await backend.script("INBOX", Self.batch([
            Self.mail("old", header: "<old>", daysAgo: 3), Self.mail("new", header: "<new>", daysAgo: 1),
            Self.mail("mid", header: "<mid>", daysAgo: 2),
        ], cursor: "c1"))
        await backend.scriptBody("mid", .failure(.transient(underlying: URLError(.timedOut))))
        let worker = worker(backend)

        await #expect(throws: BackendError.self) { try await worker.runPass() }
        #expect(try store.snapshot().bodiedMessageIDs.count == 1)
        try await worker.runPass()

        #expect(await backend.bodyCalls == ["new", "mid", "mid", "old"])
        #expect(try store.snapshot().bodiedMessageIDs.count == 3)
    }

    @Test func requestedBodyGoesFirst() async throws {
        let backend = FakeMailBackend(accountID: account.id, mailboxes: ["INBOX"])
        await backend.script("INBOX", Self.batch([
            Self.mail("old", header: "<old>", daysAgo: 3), Self.mail("new", header: "<new>", daysAgo: 1),
            Self.mail("mid", header: "<mid>", daysAgo: 2),
        ], cursor: "c1"))
        await backend.scriptBody("new", .failure(.transient(underlying: URLError(.timedOut))))
        let worker = worker(backend)
        await #expect(throws: BackendError.self) { try await worker.runPass() }
        let oldest = try #require(try store.snapshot().messages.first { $0.messageIDHeader == "<old>" })

        await worker.prioritise(oldest.id)
        try await worker.runPass()

        #expect(await backend.bodyCalls == ["new", "old", "new", "mid"])
    }

    /// Phase 3 final review I1: during a long full pass, a body asked for is fetched between
    /// pages, so an opened message doesn't wait for every page (spec section 5). The pass
    /// itself goes on as before.
    @Test func requestedBodyIsFetchedBetweenPages() async throws {
        let backend = FakeMailBackend(accountID: account.id, mailboxes: ["Archive", "INBOX"])
        await backend.script("Archive", Self.batch([Self.mail("a1", header: "<a1>", daysAgo: 5)], cursor: "a-a"))
        await backend.script("INBOX",
            Self.batch([Self.mail("i1", header: "<i1>", daysAgo: 1)], cursor: "i-a", more: true),
            Self.batch([Self.mail("i2", header: "<i2>", daysAgo: 2)], cursor: "i-b", more: true),
            Self.batch([Self.mail("i3", header: "<i3>", daysAgo: 3)], cursor: "i-c"))
        await backend.hold("INBOX")
        let worker = worker(backend)
        let pass = Task { try await worker.runPass() }
        #expect(try await eventually("page 1 of the inbox is on its way") { await backend.heldCount == 1 })
        let opened = try #require(try store.snapshot().messages.first { $0.messageIDHeader == "<a1>" })

        await worker.prioritise(opened.id)
        await backend.release()
        try await pass.value

        let calls = await backend.calls
        #expect(calls == [
            "fetch Archive -", "fetch INBOX -", "body a1", "fetch INBOX i-a", "fetch INBOX i-b", "body i1", "body i2", "body i3",
        ])
        #expect(try store.snapshot().bodiedMessageIDs.count == 4)
        let inbox = try mailbox("INBOX")
        #expect(try store.syncPosition(account: account.id, mailbox: inbox.id) == SyncPosition(cursor: "i-c", fullPassGeneration: nil))
    }

    /// A body asked for that fails between pages is tried again after the next page; the header
    /// pass doesn't fail with it.
    @Test func requestedBodyThatFailsBetweenPagesLeavesThePassAlone() async throws {
        let backend = FakeMailBackend(accountID: account.id, mailboxes: ["Archive", "INBOX"])
        await backend.script("Archive", Self.batch([Self.mail("a1", header: "<a1>", daysAgo: 5)], cursor: "a-a"))
        await backend.script("INBOX",
            Self.batch([Self.mail("i1", header: "<i1>", daysAgo: 1)], cursor: "i-a", more: true),
            Self.batch([Self.mail("i2", header: "<i2>", daysAgo: 2)], cursor: "i-b", more: true),
            Self.batch([Self.mail("i3", header: "<i3>", daysAgo: 3)], cursor: "i-c"))
        await backend.scriptBody("a1", .failure(.transient(underlying: URLError(.timedOut))))
        await backend.hold("INBOX")
        let worker = worker(backend)
        let pass = Task { try await worker.runPass() }
        #expect(try await eventually("page 1 of the inbox is on its way") { await backend.heldCount == 1 })
        let opened = try #require(try store.snapshot().messages.first { $0.messageIDHeader == "<a1>" })

        await worker.prioritise(opened.id)
        await backend.release()
        try await pass.value

        let calls = await backend.calls
        #expect(calls == [
            "fetch Archive -", "fetch INBOX -", "body a1", "fetch INBOX i-a", "body a1", "fetch INBOX i-b", "body i1", "body i2", "body i3",
        ])
        #expect(try store.snapshot().bodiedMessageIDs.count == 4)
        #expect(try store.accounts().first?.syncStatus == .ok)
    }

    @Test func aBodyThatFailsDoesNotStopTheRest() async throws {
        let backend = FakeMailBackend(accountID: account.id, mailboxes: ["INBOX"])
        await backend.script("INBOX", Self.batch([
            Self.mail("old", header: "<old>", daysAgo: 3), Self.mail("new", header: "<new>", daysAgo: 1),
            Self.mail("mid", header: "<mid>", daysAgo: 2),
        ], cursor: "c1"))
        await backend.scriptBody("mid", .failure(.permanent(underlying: URLError(.cannotDecodeContentData))))

        try await worker(backend).runPass()

        #expect(await backend.bodyCalls == ["new", "mid", "old"])
        let snapshot = try store.snapshot()
        let mid = try #require(snapshot.messages.first { $0.messageIDHeader == "<mid>" })
        #expect(snapshot.bodiedMessageIDs.count == 2)
        #expect(!snapshot.bodiedMessageIDs.contains(mid.id))
    }

    /// A body asked for after the message moved on another device: that copy is skipped, and
    /// the copy in its new mailbox is fetched on the next pass (final review, I2).
    @Test func movedMessageBodyIsFetchedFromItsNewMailbox() async throws {
        let backend = FakeMailBackend(accountID: account.id, mailboxes: ["INBOX", "Archive"])
        await backend.script("INBOX", Self.batch([Self.mail("i-1", header: "<moved>")], cursor: "c1"),
                             Self.batch([], removed: ["i-1"], cursor: "c2"))
        await backend.script("Archive", Self.batch([], cursor: "a1"), Self.batch([Self.mail("a-1", header: "<moved>")], cursor: "a2"))
        await backend.scriptBody("i-1", .failure(.permanent(underlying: URLError(.fileDoesNotExist))))
        let worker = worker(backend)

        try await worker.runPass()
        try await worker.runPass()

        #expect(await backend.bodyCalls == ["i-1", "a-1"])
        #expect(try store.snapshot().messages.count == 1)
        #expect(try store.bodyQueue(account: account.id, limit: 10).isEmpty, "the moved message has its body")
    }

    // MARK: The running engine

    /// RF-3: an account that needs signing in keeps its data, and the others keep syncing.
    @Test func needsSignInKeepsDataAndOtherAccountsSync() async throws {
        let work = Self.account("Work")
        try store.save(work)
        let personalBackend = FakeMailBackend(accountID: account.id, mailboxes: ["INBOX"])
        await personalBackend.script("INBOX", Self.batch([Self.mail("p-1", header: "<p>")], cursor: "c1"))
        await personalBackend.scriptList(.success(()), .failure(.needsSignIn))
        let workBackend = FakeMailBackend(accountID: work.id, mailboxes: ["INBOX"])
        await workBackend.script("INBOX", Self.batch([Self.mail("w-1", header: "<w>")], cursor: "c1"))
        let clock = ManualClock()
        let backends: [Account.ID: FakeMailBackend] = [account.id: personalBackend, work.id: workBackend]
        let engine = SyncEngine(store: store, backend: { backends[$0.id] }, parseBody: Self.parse, clock: clock)
        await engine.start()
        let store = self.store
        #expect(try await eventually("first passes") { try store.snapshot().messages.count == 2 })

        #expect(try await eventually("both idle") { clock.hasSleeper(endingIn: .seconds(300)) })
        clock.advance(by: .seconds(300))

        let personal = account.id
        #expect(try await eventually("needs sign-in") { try store.accounts().first { $0.id == personal }?.syncStatus == .needsSignIn })
        #expect(try await eventually("work synced again") { await workBackend.listCalls == 2 })
        #expect(try store.snapshot().messages.count == 2)
        #expect(try store.accounts().first { $0.id == work.id }?.syncStatus == .ok)
        await engine.stop()
    }

    /// Task 1.9: "Sign in again" stores the new password and restarts the account's worker.
    @Test func stoppedAccountStartsAgain() async throws {
        let backend = FakeMailBackend(accountID: account.id, mailboxes: ["INBOX"])
        await backend.scriptList(.failure(.needsSignIn), .success(()))
        await backend.script("INBOX", Self.batch([Self.mail("1", header: "<1>")], cursor: "c1"))
        let engine = SyncEngine(store: store, backend: { _ in backend }, parseBody: Self.parse, clock: ManualClock())
        await engine.start()
        let store = self.store
        #expect(try await eventually("needs sign-in") { try store.accounts().first?.syncStatus == .needsSignIn })

        try store.setSyncStatus(.ok, for: account.id)
        await engine.stop(account: account.id)
        await engine.start()

        #expect(try await eventually("synced after signing in") { try store.snapshot().messages.count == 1 })
        await engine.stop()
    }

    @Test func passStampsLastSynced() async throws {
        let backend = FakeMailBackend(accountID: account.id, mailboxes: ["INBOX"])
        #expect(try store.accounts().first?.lastSyncedAt == nil)
        try await worker(backend).runPass()
        let stamped = try #require(try store.accounts().first?.lastSyncedAt)
        #expect(abs(stamped.timeIntervalSinceNow) < 60)
    }

    @Test func transientErrorsBackOffWithoutNeedingSignIn() async throws {
        let backend = FakeMailBackend(accountID: account.id, mailboxes: ["INBOX"])
        let lost = BackendError.transient(underlying: URLError(.notConnectedToInternet))
        await backend.scriptList(.failure(lost), .failure(lost), .success(()))
        let clock = ManualClock()
        let engine = SyncEngine(store: store, backend: { _ in backend }, parseBody: Self.parse, clock: clock)
        await engine.start()

        #expect(try await eventually("backing off 1 s") { clock.hasSleeper(endingIn: .seconds(1)) })
        #expect(await backend.listCalls == 1)
        clock.advance(by: .seconds(1))
        #expect(try await eventually("backing off 2 s") { clock.hasSleeper(endingIn: .seconds(2)) })
        #expect(await backend.listCalls == 2)
        clock.advance(by: .seconds(2))
        #expect(try await eventually("third try") { await backend.listCalls == 3 })
        #expect(try store.accounts().first?.syncStatus == .ok)
        await engine.stop()
    }

    // MARK: Errors on the account row (task 2.0a)

    struct Refusal: Error {}
    static let lost = BackendError.transient(underlying: URLError(.notConnectedToInternet))

    @Test func repeatedConnectionFailuresShowOnTheAccount() async throws {
        let backend = FakeMailBackend(accountID: account.id, mailboxes: ["INBOX"])
        await backend.scriptList(.failure(Self.lost), .failure(Self.lost), .failure(Self.lost), .success(()))
        let worker = worker(backend)

        for _ in 1...2 { await #expect(throws: BackendError.self) { try await worker.runPass() } }
        #expect(try store.accounts().first?.syncStatus == .ok, "two failed passes stay quiet")
        await #expect(throws: BackendError.self) { try await worker.runPass() }
        #expect(try store.accounts().first?.syncStatus == .failing(reason: "Couldn't connect to the server. Fermata keeps trying."))

        try await worker.runPass()
        #expect(try store.accounts().first?.syncStatus == .ok, "a clean pass clears it")
    }

    @Test func refusedMailboxListShowsAtOnce() async throws {
        let backend = FakeMailBackend(accountID: account.id, mailboxes: ["INBOX"])
        await backend.scriptList(.failure(.permanent(underlying: Refusal())), .success(()))
        let clock = ManualClock()
        let engine = SyncEngine(store: store, backend: { _ in backend }, parseBody: Self.parse, clock: clock)
        await engine.start()

        #expect(try await eventually("backing off 1 s") { clock.hasSleeper(endingIn: .seconds(1)) })
        #expect(try store.accounts().first?.syncStatus == .failing(reason: "The server refused to list mailboxes."))
        clock.advance(by: .seconds(1))
        #expect(try await eventually("tried again") { await backend.listCalls == 2 })
        #expect(try await eventually("cleared") { (try? store.accounts().first?.syncStatus) == .ok })
        await engine.stop()
    }

    @Test func refusedMailboxShowsItsName() async throws {
        let backend = FakeMailBackend(accountID: account.id, mailboxes: ["INBOX", "Archive"])
        await backend.script("Archive", .failure(.permanent(underlying: Refusal())))

        try await worker(backend).runPass()

        #expect(try store.accounts().first?.syncStatus == .failing(reason: "“Archive”: the server refused a request."))
    }

    /// Task 1.5: a change pushed by the backend (IMAP IDLE) runs a pass without waiting for the poll.
    @Test func pushedChangeRunsAPass() async throws {
        let backend = FakeMailBackend(accountID: account.id, mailboxes: ["INBOX"])
        await backend.script("INBOX", Self.batch([Self.mail("1", header: "<1>")], cursor: "c1"),
                             Self.batch([Self.mail("2", header: "<2>")], cursor: "c2"))
        let clock = ManualClock()
        let engine = SyncEngine(store: store, backend: { _ in backend }, parseBody: Self.parse, clock: clock)
        await engine.start()
        let store = self.store
        #expect(try await eventually("first pass") { try store.snapshot().messages.count == 1 })

        backend.push("INBOX")

        #expect(try await eventually("pushed pass") { try store.snapshot().messages.count == 2 })
        await engine.stop()
    }

    /// Task 3.3a: a backend that names its poll interval (Gmail: 60 s) is polled at it, not at the engine's.
    @Test func pollsAtTheBackendsInterval() async throws {
        let fake = FakeMailBackend(accountID: account.id, mailboxes: ["INBOX"])
        let backend = PollingBackend(fake: fake, pollInterval: .seconds(60))
        let clock = ManualClock()
        let engine = SyncEngine(store: store, backend: { _ in backend }, parseBody: Self.parse, clock: clock)
        await engine.start()

        #expect(try await eventually("waiting 60 s after the first pass") { clock.hasSleeper(endingIn: .seconds(60)) })
        #expect(await fake.listCalls == 1)
        clock.advance(by: .seconds(60))

        #expect(try await eventually("polled") { await fake.listCalls == 2 })
        await engine.stop()
    }

    /// A resync asked for while a pass is fetching that mailbox must not empty it (final review, C1).
    @Test func resyncDuringAFetchKeepsTheMail() async throws {
        let backend = FakeMailBackend(accountID: account.id, mailboxes: ["INBOX"])
        await backend.serve("INBOX", [Self.mail("1", header: "<1>"), Self.mail("2", header: "<2>"), Self.mail("3", header: "<3>")])
        let engine = SyncEngine(store: store, backend: { _ in backend }, parseBody: Self.parse, clock: ManualClock())
        await engine.start()
        let store = self.store
        let accountID = account.id
        #expect(try await eventually("first sync") { try store.snapshot().messages.count == 3 })
        let inbox = try mailbox("INBOX")

        await backend.hold("INBOX")
        backend.push("INBOX")
        #expect(try await eventually("a pass is fetching the inbox") { await backend.heldCount == 1 })
        await engine.resync(mailbox: inbox.id)
        await backend.release()

        #expect(try await eventually("the inbox is fetched again from the start") {
            await backend.fetchCalls.dropFirst(2).contains { $0.cursor == nil }
        })
        #expect(try await eventually("the full pass finished") {
            try store.syncPosition(account: accountID, mailbox: inbox.id).fullPassGeneration == nil
        })
        #expect(try store.snapshot().messages.count == 3)
        await engine.stop()
    }

    @Test func resyncMailboxStartsAFullPass() async throws {
        let backend = FakeMailBackend(accountID: account.id, mailboxes: ["INBOX"])
        await backend.script("INBOX", Self.batch([Self.mail("1", header: "<1>")], cursor: "c1"),
                             Self.batch([Self.mail("1", header: "<1>")], cursor: "c2"))
        let clock = ManualClock()
        let engine = SyncEngine(store: store, backend: { _ in backend }, parseBody: Self.parse, clock: clock)
        await engine.start()
        #expect(try await eventually("first pass") { await backend.fetchCalls.count == 1 })
        let inbox = try mailbox("INBOX")

        await engine.resync(mailbox: inbox.id)

        #expect(try await eventually("second pass") { await backend.fetchCalls.count == 2 })
        #expect(await backend.fetchCalls.map(\.cursor) == [nil, nil])
        await engine.stop()
    }
}

/// A scripted backend that names its own poll interval, as Gmail does (task 3.3a).
private struct PollingBackend: MailBackend, MailPolling {
    let fake: FakeMailBackend
    let pollInterval: Duration

    var accountID: Account.ID { fake.accountID }
    func listMailboxes() async throws -> [RemoteMailbox] { try await fake.listMailboxes() }
    func fetchChanges(in mailbox: RemoteMailbox.ID, since cursor: SyncCursor?) async throws -> MailChangeSet {
        try await fake.fetchChanges(in: mailbox, since: cursor)
    }
    func fetchBody(of message: RemoteMessage.ID) async throws -> RawMessage { try await fake.fetchBody(of: message) }
    func apply(_ action: MailAction) async throws { try await fake.apply(action) }
    func send(_ message: OutgoingMessage) async throws -> RemoteMessage.ID { try await fake.send(message) }
}
