import FermataCore
import FermataSync
import Foundation
import Testing
@testable import FermataScreens

/// Task 1.9: the app's store, engine and Keychain together.
struct SyncControllerTests {
    static let secret = "zqxw-vtsr-ponm-lkji"

    /// iCloud refusing the stored password.
    actor RefusingBackend: MailBackend {
        nonisolated let accountID: Account.ID
        init(accountID: Account.ID) { self.accountID = accountID }
        func listMailboxes() async throws -> [RemoteMailbox] { throw BackendError.needsSignIn }
        func fetchChanges(in mailbox: RemoteMailbox.ID, since cursor: SyncCursor?) async throws -> MailChangeSet {
            throw BackendError.needsSignIn
        }
        func fetchBody(of message: RemoteMessage.ID) async throws -> RawMessage { throw BackendError.needsSignIn }
        func apply(_ action: MailAction) async throws { throw BackendError.needsSignIn }
        func send(_ message: OutgoingMessage) async throws -> RemoteMessage.ID { throw BackendError.needsSignIn }
    }

    @Test func removingAnAccountLeavesNothingBehind() async throws {
        let test = try TestController()
        let account = iCloudAccount()
        try await test.controller.add(account, password: Self.secret)
        try test.keychain.set("token", account: account.id, kind: .refreshToken)
        let inbox = Mailbox(id: UUID(), accountID: account.id, name: "INBOX", role: .inbox, providerID: "INBOX", unreadCount: 0)
        try test.controller.store.saveMailboxes([inbox], for: account.id)

        try await test.controller.remove(account.id)

        let snapshot = try test.controller.store.snapshot()
        #expect(snapshot.accounts.isEmpty && snapshot.mailboxes.isEmpty)
        #expect(try test.keychain.get(account: account.id, kind: .appPassword) == nil)
        #expect(try test.keychain.get(account: account.id, kind: .refreshToken) == nil)
    }

    @Test func secretNeverReachesTheDatabaseFile() async throws {
        let test = try TestController()
        let account = iCloudAccount()
        try await test.controller.add(account, password: Self.secret)
        try test.controller.store.setSyncStatus(.ok, for: account.id, syncedAt: Date())

        let files = try test.databaseFiles()
        #expect(!files.isEmpty)
        for needle in [Data(Self.secret.utf8), Data(Self.secret.utf16.flatMap { [UInt8($0 & 0xFF), UInt8($0 >> 8)] })] {
            for file in files {
                #expect(file.range(of: needle) == nil)
            }
        }
        #expect(files.contains { $0.range(of: Data(account.address.utf8)) != nil }, "the scan reads what the store wrote")
        try await test.controller.remove(account.id)
    }

    @Test func resyncDropsTheCursor() async throws {
        let test = try TestController()
        let account = iCloudAccount()
        try await test.controller.add(account, password: Self.secret)
        let inbox = Mailbox(id: UUID(), accountID: account.id, name: "INBOX", role: .inbox, providerID: "INBOX", unreadCount: 0)
        let archive = Mailbox(id: UUID(), accountID: account.id, name: "Archive", role: .archive, providerID: "Archive", unreadCount: 0)
        let store = test.controller.store
        try store.saveMailboxes([inbox, archive], for: account.id)
        for mailbox in [inbox, archive] {
            try store.apply(MailboxChanges(accountID: account.id, mailboxID: mailbox.id, upserted: [], removedRemoteUIDs: [], cursor: "cursor-1", resyncGeneration: nil, finishesResync: false))
        }
        let model = try fixtureModel()
        model.apply(try store.snapshot())
        model.syncController = test.controller
        model.navigator.screen = .mail(.allInboxes)

        #expect(model.mailboxesToResync == [inbox.id])
        await model.resyncCurrentMailbox()

        #expect(try store.syncPosition(account: account.id, mailbox: inbox.id).cursor == nil)
        #expect(try store.syncPosition(account: account.id, mailbox: inbox.id).fullPassGeneration != nil)
        #expect(try store.syncPosition(account: account.id, mailbox: archive.id).cursor == "cursor-1", "only the mailbox on screen")
        model.navigator.screen = .mail(.folder(archive.id))
        #expect(model.mailboxesToResync == [archive.id], "a folder row resyncs that folder")
        model.navigator.screen = .mail(.flagged)
        #expect(model.mailboxesToResync.isEmpty, "Flagged is a view, not a mailbox")
        try await test.controller.remove(account.id)
    }

    /// Owner's decision (2026-12-02): the name on sent mail is set per account in Accounts settings.
    @Test func senderNameIsSavedForItsAccount() async throws {
        let test = try TestController()
        let work = iCloudAccount("work@icloud.test"), personal = iCloudAccount("personal@icloud.test")
        try await test.controller.add(work, password: Self.secret)
        try await test.controller.add(personal, password: Self.secret)

        test.controller.setSenderName("Maja Kranjc", for: work.id)

        let accounts = try test.controller.store.accounts()
        #expect(accounts.first { $0.id == work.id }?.senderName == "Maja Kranjc")
        #expect(accounts.first { $0.id == personal.id }?.senderName == nil)
        await test.controller.stop()
        try await test.controller.remove(work.id)
        try await test.controller.remove(personal.id)
    }

    /// Task 3.5: a Google account syncs through Gmail with the refresh token in the Keychain; a
    /// build without a client ID gives it no backend.
    @Test func googleAccountGetsAGmailBackend() async throws {
        let keychain = Keychain(service: "com.fermata-mail.tests.\(UUID())", store: .fileBased)
        let client = GoogleOAuthClient(clientID: "test-client.apps.googleusercontent.com", transport: StubGoogle())
        let account = googleAccount()
        let backends = SyncController.backends(keychain: keychain, google: client)

        let backend = try #require(backends(account) as? GmailBackend)
        #expect(backend.accountID == account.id)
        #expect(backends(iCloudAccount()) is IMAPBackend)
        let withoutClientID = SyncController.backends(keychain: keychain, google: nil)
        #expect(withoutClientID(account) == nil)

        // No refresh token in the Keychain: Gmail asks for sign-in before any request.
        let error = await #expect(throws: BackendError.self) { try await backend.listMailboxes() }
        guard case .needsSignIn? = error else {
            Issue.record("expected needsSignIn, got \(String(describing: error))")
            return
        }
    }

    @Test func needsSignInShowsOnTheAccountRow() async throws {
        let test = try TestController(backend: { RefusingBackend(accountID: $0.id) })
        let account = iCloudAccount()
        try await test.controller.add(account, password: Self.secret)
        let store = test.controller.store

        #expect(try await eventually { try store.accounts().first?.syncStatus == .needsSignIn })
        let refused = try #require(try store.accounts().first)
        #expect(AccountsSettingsModel.status(for: refused, now: Date(), Calendar.current) == "Needs sign-in")
        #expect(AccountsSettingsModel.offersSignInAgain(refused))
        #expect(!AccountsSettingsModel.offersSignInAgain(account))
        await test.controller.stop()
        try await test.controller.remove(account.id)
    }
}
