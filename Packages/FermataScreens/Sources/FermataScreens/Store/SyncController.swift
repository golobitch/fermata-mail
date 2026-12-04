import FermataCore
import FermataSync
import Foundation

/// The app's hold on mail (task 1.9): the database, the store, the sync engine and the Keychain.
/// Accounts are added, signed in again and removed only here, so a secret and its account
/// arrive and leave together.
public final class SyncController {
    typealias Backends = @Sendable (Account) -> (any MailBackend)?

    public let store: MailStore
    /// Kept summaries, and what a summary reads (spec section 15).
    public let summaries: SummaryStore
    let keychain: Keychain
    /// Google sign-in for Add Google account; `nil` when this build has no client ID (plan call 11).
    public let googleClient: GoogleOAuthClient?
    private let engine: SyncEngine

    /// Received attachments, fetched on first open, one folder per account (task 2.8).
    let attachmentsFolder: URL
    /// The time queued actions are stamped with, and a Send counts its delay from; tests fix it.
    var now: () -> Date = Date.init

    init(database: AppDatabase, keychain: Keychain, backend: @escaping Backends, google: GoogleOAuthClient? = nil,
         attachments: URL = SyncController.defaultAttachmentsFolder) {
        attachmentsFolder = attachments
        store = MailStore(database)
        summaries = SummaryStore(database)
        self.keychain = keychain
        googleClient = google
        engine = SyncEngine(store: store, backend: backend, parseBody: MIMEParser.parse)
    }

    /// iCloud accounts sync over IMAP, reading their app-specific password from the Keychain at
    /// each sign-in. Google accounts sync over the Gmail API, refreshing their access token from
    /// the refresh token in the Keychain (task 3.5); without a client ID they don't sync. Other
    /// providers arrive in later phases.
    nonisolated static func backends(keychain: Keychain, google: GoogleOAuthClient?) -> Backends {
        { account in
            let id = account.id
            switch account.provider {
            case .iCloud:
                return IMAPBackend(accountID: id, server: .iCloud(address: account.address), password: {
                    guard let password = try keychain.get(account: id, kind: .appPassword) else { throw BackendError.needsSignIn }
                    return password
                }, smtp: .iCloud(address: account.address))
            case .google:
                guard let google else { return nil }
                let tokens = GoogleTokens(client: google, refreshToken: { try keychain.get(account: id, kind: .refreshToken) })
                return GmailBackend(accountID: id, tokens: tokens)
            case .standards:
                return nil
            }
        }
    }

    public func start() async {
        await engine.start()
    }

    func stop() async {
        await engine.stop()
    }

    /// Saves the password, then the account, then starts syncing it.
    func add(_ account: Account, password: String) async throws {
        try await add(account, secret: password, kind: .appPassword)
    }

    /// Task 3.5: saves the refresh token, then the account (plan call 12), then starts syncing it.
    func add(_ account: Account, refreshToken: String) async throws {
        try await add(account, secret: refreshToken, kind: .refreshToken)
    }

    /// An account that can't be saved takes its secret with it, so no item is left orphaned.
    private func add(_ account: Account, secret: String, kind: Keychain.Kind) async throws {
        try keychain.set(secret, account: account.id, kind: kind)
        do {
            try store.save(account)
        } catch {
            try? keychain.delete(account: account.id, kind: kind)
            throw error
        }
        await engine.start()
    }

    /// The name on mail sent from the account (Accounts settings); a blank name clears it.
    public func setSenderName(_ name: String, for id: Account.ID) {
        try? store.setSenderName(name, for: id)
    }

    /// Replaces the password of an account that needs signing in, and syncs it again.
    func signInAgain(_ id: Account.ID, password: String) async throws {
        try await signInAgain(id, secret: password, kind: .appPassword)
    }

    /// Task 3.5: replaces the refresh token of a Google account that needs signing in, and syncs
    /// it again.
    func signInAgain(_ id: Account.ID, refreshToken: String) async throws {
        try await signInAgain(id, secret: refreshToken, kind: .refreshToken)
    }

    private func signInAgain(_ id: Account.ID, secret: String, kind: Keychain.Kind) async throws {
        try keychain.set(secret, account: id, kind: kind)
        try store.setSyncStatus(.ok, for: id)
        await engine.stop(account: id)
        await engine.start()
    }

    static var defaultAttachmentsFolder: URL {
        let support = (try? FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true))
            ?? FileManager.default.temporaryDirectory
        return support.appending(path: "Fermata/Attachments", directoryHint: .isDirectory)
    }

    /// Task 2.8: the attachment's file, fetched if it isn't on disk yet.
    public func download(_ attachment: Attachment) async throws -> URL {
        try await engine.download(attachment.id, into: attachmentsFolder)
    }

    /// Stops the account, deletes everything the store holds for it, its attachments' files,
    /// and its Keychain items.
    public func remove(_ id: Account.ID) async throws {
        await engine.stop(account: id)
        try store.deleteAccount(id)
        try? FileManager.default.removeItem(at: attachmentsFolder.appending(path: id.uuidString, directoryHint: .isDirectory))
        try keychain.delete(account: id, kind: .appPassword)
        try keychain.delete(account: id, kind: .refreshToken)
    }

    /// "Resync This Mailbox": each mailbox's next pass rebuilds it from the server.
    func resync(_ mailboxes: [Mailbox.ID]) async {
        for mailbox in mailboxes {
            await engine.resync(mailbox: mailbox)
        }
    }

    public func loadBody(of message: Message.ID) async {
        await engine.loadBody(of: message)
    }

    /// Task 2.7a: the message's inline images, fetched when it is opened.
    public func inlineParts(of message: Message.ID) async -> [InlinePart] {
        await engine.inlineParts(of: message)
    }

    /// Task 2.2: queues the person's action and wakes the account's runner. The next snapshot
    /// already shows its effect. A database that refuses the write leaves the screen unchanged.
    func perform(_ kind: OutboxAction.Kind, account: Account.ID) {
        let date = now()
        let action = OutboxAction(id: UUID(), accountID: account, kind: kind, origin: .user, needsApproval: false,
                                  approvedAt: nil, state: .queued, createdAt: date, modifiedAt: date)
        guard (try? store.enqueue(action)) != nil else { return }
        wake(account)
    }

    /// The account's runner looks at its outbox again.
    private func wake(_ account: Account.ID) {
        let engine = engine
        Task { await engine.outboxChanged(account: account) }
    }

    /// After the Mac wakes, every account's runner looks again at once, rather than waiting
    /// for a timer set before the sleep (plan call 12).
    public func wakeOutboxes() {
        for account in (try? store.accounts()) ?? [] { wake(account.id) }
    }

    // MARK: Drafts (task 2.5b)

    public func saveDraft(_ draft: Draft) {
        try? store.save(draft)
    }

    func queueDraftSave(_ id: Draft.ID, account: Account.ID) {
        perform(.saveDraft(draftID: id), account: account)
    }

    /// Send delay: held for `delay` whole seconds, then sent; with 0 it is due at once. `nil`
    /// when the draft already has a send waiting (plan call 2), or the database refused it.
    func send(draftID: Draft.ID, account: Account.ID, delay: Int) -> OutboxAction.ID? {
        guard let id = try? store.enqueueSend(draftID: draftID, account: account, origin: .user, needsApproval: false,
                                              at: now(), delay: delay) else { return nil }
        wake(account)
        return id
    }

    func discardDraft(_ id: Draft.ID, messageIDHeader: String, account: Account.ID) {
        try? store.deleteDraft(id)
        perform(.deleteDraft(messageIDHeader: messageIDHeader), account: account)
    }

    /// Task 2.7: "Always for this sender".
    public func allowRemoteContent(from address: String) {
        try? store.allowRemoteContent(from: address)
    }

    /// Dark mode, DM6: "Always for" a sender's original colours, or "Undo".
    public func setOriginalColours(_ original: Bool, for address: String) {
        try? store.setOriginalColours(original, for: address)
    }

    public func references(of message: Message.ID) -> [String] {
        (try? store.references(of: message)) ?? []
    }

    public func draft(_ id: Draft.ID) -> Draft? {
        try? store.draft(id)
    }

    public func draft(messageIDHeader: String, account: Account.ID) -> Draft? {
        try? store.draft(messageIDHeader: messageIDHeader, account: account)
    }

    /// Task 2.4: snoozes live only in the store (answer 2).
    func snooze(_ messages: [Message.ID], until: Date) {
        try? store.snooze(messages, until: until)
    }

    func clearReturnedSnooze(of message: Message.ID) {
        try? store.clearReturnedSnooze(of: message, now: Date())
    }

    func dismissFailure(_ id: OutboxAction.ID) {
        try? store.dismissFailed(id)
    }
}

/// Send delay: the store decides Undo, Edit and Send now, each in one write (plan call 15). A
/// database that refuses the write answers `.missing`, never a withdrawal: the desk then leaves
/// the send listed, and the screen unchanged.
extension SyncController: SendLedger {
    public func withdraw(_ id: OutboxAction.ID) -> SendWithdrawal {
        (try? store.withdrawSend(id)) ?? .missing
    }

    public func withdrawRetry(_ id: OutboxAction.ID) -> SendWithdrawal {
        (try? store.withdrawRetry(id)) ?? .missing
    }

    /// The runner is waiting for the old time, so every account's runner looks again.
    public func sendNow(_ id: OutboxAction.ID, at now: Date) -> Bool {
        guard (try? store.sendNow(id, at: now)) == true else { return false }
        wakeOutboxes()
        return true
    }

    public func saveToDrafts(_ draft: Draft.ID) {
        guard let account = (try? store.draft(draft))?.accountID else { return }
        queueDraftSave(draft, account: account)
    }
}
