import FermataCore
import Foundation
import Testing
@testable import FermataScreens

/// Send delay, task 5: every waiting send in one list, and the one place Undo, Edit and Send now
/// go through (spec section 14). `now` is always passed in.
struct SendDeskTests {
    static let t0 = Date(timeIntervalSinceReferenceDate: 817_000_000)
    static let ana = EmailAddress(name: "Ana Novak", address: "ana@example.test")

    /// Answers as a test sets them, and remembers what it was asked.
    final class FakeLedger: SendLedger {
        var withdrawal: SendWithdrawal = .missing
        var retryWithdrawal: SendWithdrawal = .missing
        var sendsNow = true
        private(set) var withdrawn: [OutboxAction.ID] = []
        private(set) var retriesWithdrawn: [OutboxAction.ID] = []
        private(set) var hurried: [OutboxAction.ID] = []
        private(set) var savedToDrafts: [Draft.ID] = []

        func withdraw(_ id: OutboxAction.ID) -> SendWithdrawal {
            withdrawn.append(id)
            return withdrawal
        }

        func withdrawRetry(_ id: OutboxAction.ID) -> SendWithdrawal {
            retriesWithdrawn.append(id)
            return retryWithdrawal
        }

        func sendNow(_ id: OutboxAction.ID, at now: Date) -> Bool {
            hurried.append(id)
            return sendsNow
        }

        func saveToDrafts(_ draft: Draft.ID) {
            savedToDrafts.append(draft)
        }
    }

    static func send(_ stage: WaitingSend.Stage, subject: String = "Re: Q1 roadmap review",
                     to recipient: String = "Ana Novak", tried: Bool = false) -> WaitingSend {
        WaitingSend(id: UUID(), draftID: UUID(), accountID: FixtureIDs.work, subject: subject, firstRecipient: recipient, stage: stage,
                    tried: tried)
    }

    static func counting(_ seconds: TimeInterval, subject: String = "Re: Q1 roadmap review", to recipient: String = "Ana Novak") -> WaitingSend {
        send(.counting(until: t0.addingTimeInterval(seconds)), subject: subject, to: recipient)
    }

    static func desk(_ sends: [WaitingSend], ledger: FakeLedger = FakeLedger()) -> SendDesk {
        let desk = SendDesk(ledger: ledger)
        desk.show(sends)
        return desk
    }

    // MARK: The banner

    /// RF-S2: two sends in quick succession. The banner shows the one that goes first and
    /// counts the other.
    @Test func bannerShowsTheFirstToGo() throws {
        let later = Self.counting(55, subject: "Invoice", to: "Eva Petek")
        let first = Self.counting(28)
        let desk = Self.desk([later, first])

        let banner = try #require(desk.banner(at: Self.t0, outboxOpen: false))

        #expect(banner.sendID == first.id)
        #expect(banner.clock == "0:28")
        #expect(banner.about == "Re: Q1 roadmap review, to Ana Novak")
        #expect(banner.moreWaiting == "1 more waiting")
        #expect(desk.banner(at: Self.t0.addingTimeInterval(28), outboxOpen: false)?.sendID == later.id, "then the next")
    }

    @Test func bannerHides() {
        let counting = Self.counting(28)
        #expect(Self.desk([counting]).banner(at: Self.t0, outboxOpen: true) == nil, "the Outbox shows the same controls")
        #expect(Self.desk([Self.send(.due), Self.send(.stalled), Self.send(.sending)]).banner(at: Self.t0, outboxOpen: false) == nil,
                "nothing counting")
        #expect(Self.desk([counting]).banner(at: Self.t0.addingTimeInterval(28), outboxOpen: false) == nil, "at 0:00")
        #expect(Self.desk([counting]).banner(at: Self.t0.addingTimeInterval(27.5), outboxOpen: false)?.clock == "0:01")

        let alone = Self.desk([counting, Self.send(.stalled), Self.send(.sending), Self.send(.failed(reason: "Refused."))])
        #expect(alone.banner(at: Self.t0, outboxOpen: false)?.moreWaiting == nil, "a stalled send is never counted")
        let withDue = Self.desk([counting, Self.send(.stalled), Self.send(.due), Self.counting(40)])
        #expect(withDue.banner(at: Self.t0, outboxOpen: false)?.moreWaiting == "2 more waiting")
    }

    @Test func clockText() {
        #expect(SendDesk.clock(28) == "0:28")
        #expect(SendDesk.clock(27.2) == "0:28", "rounded up")
        #expect(SendDesk.clock(60) == "1:00")
        #expect(SendDesk.clock(120) == "2:00")
        #expect(SendDesk.clock(0.4) == "0:01")
        #expect(SendDesk.clock(-3) == "0:00")
    }

    // MARK: Undo, Edit and Send now

    @Test func undoWins() {
        let ledger = FakeLedger()
        let send = Self.counting(28)
        ledger.withdrawal = .withdrawn(draftID: send.draftID)
        let desk = Self.desk([send], ledger: ledger)

        let outcome = desk.undo(send.id)

        #expect(outcome == .backInDrafts, "no draft to open")
        #expect(ledger.withdrawn == [send.id])
        #expect(ledger.savedToDrafts == [send.draftID])
        #expect(desk.line == "Back in Drafts. Nothing was sent.")
        #expect(desk.sends.isEmpty)
    }

    @Test func undoLoses() {
        let ledger = FakeLedger()
        let send = Self.counting(28)
        ledger.withdrawal = .started
        let desk = Self.desk([send], ledger: ledger)

        #expect(desk.undo(send.id) == .alreadySent(subject: "Re: Q1 roadmap review"))
        #expect(ledger.savedToDrafts.isEmpty)
        #expect(desk.line == "“Re: Q1 roadmap review” was already sent.")
    }

    /// RF-S3: Edit opens the draft only when it won.
    @Test func editWinsAndLoses() {
        let ledger = FakeLedger()
        let send = Self.counting(28)
        let desk = Self.desk([send], ledger: ledger)

        ledger.withdrawal = .started
        #expect(desk.edit(send.id) == .alreadySent(subject: "Re: Q1 roadmap review"), "no window")
        #expect(desk.line == "“Re: Q1 roadmap review” was already sent.")

        ledger.withdrawal = .withdrawn(draftID: send.draftID)
        desk.line = nil
        #expect(desk.edit(send.id) == .editing(send.draftID))
        #expect(desk.line == nil, "the window is the answer")
        #expect(ledger.savedToDrafts.isEmpty, "Compose saves it when it closes")
        #expect(desk.sends.isEmpty)
        #expect(ledger.retriesWithdrawn.isEmpty)
    }

    /// Owner's answer 4: a send that has been tried offers Edit only. Edit takes the retry back
    /// unless the runner is sending it.
    @Test func editOnATriedSend() {
        let ledger = FakeLedger()
        let stalled = Self.send(.stalled, subject: "Re: Invoice 2026-118", to: "Eva Petek", tried: true)
        let desk = Self.desk([stalled], ledger: ledger)

        #expect(desk.undo(stalled.id) == .nothingWaiting)
        #expect(ledger.withdrawn.isEmpty && desk.sends == [stalled] && desk.line == nil, "Undo changes nothing")

        ledger.retryWithdrawal = .started
        #expect(desk.edit(stalled.id) == .alreadySent(subject: "Re: Invoice 2026-118"))
        #expect(desk.line == "“Re: Invoice 2026-118” is being sent.")

        ledger.retryWithdrawal = .withdrawn(draftID: stalled.draftID)
        desk.line = nil
        #expect(desk.edit(stalled.id) == .editing(stalled.draftID))
        #expect(desk.line == nil, "no “Nothing was sent”: an earlier try may have gone")
        #expect(ledger.retriesWithdrawn == [stalled.id, stalled.id])
        #expect(ledger.withdrawn.isEmpty, "never the plain withdrawal")
        #expect(ledger.savedToDrafts.isEmpty)
    }

    /// Owner's answer 4: Open Draft on a failed send opens its draft. A failed send can't go, so
    /// nothing is taken back, and its row stays for Dismiss.
    @Test func editOnAFailedSendOpensItsDraft() {
        let ledger = FakeLedger()
        let failed = Self.send(.failed(reason: "The server refused the change."), tried: true)
        let desk = Self.desk([failed], ledger: ledger)

        #expect(desk.edit(failed.id) == .editing(failed.draftID))
        #expect(ledger.withdrawn.isEmpty && ledger.retriesWithdrawn.isEmpty, "nothing to take back")
        #expect(desk.sends == [failed], "it stays for Dismiss")
        #expect(desk.line == nil)
        #expect(desk.undo(failed.id) == .nothingWaiting, "still no Undo")
    }

    /// Owner's answer 4: a tried send that the runner is trying again at this moment is being
    /// sent; a first try the runner has was already sent.
    @Test func editWhileTheRunnerTriesAgain() {
        let ledger = FakeLedger()
        let retrying = Self.send(.sending, subject: "Re: Invoice 2026-118", to: "Eva Petek", tried: true)
        let first = Self.send(.sending)
        let desk = Self.desk([retrying, first], ledger: ledger)
        ledger.retryWithdrawal = .started
        ledger.withdrawal = .started

        #expect(desk.edit(retrying.id) == .alreadySent(subject: "Re: Invoice 2026-118"))
        #expect(desk.line == "“Re: Invoice 2026-118” is being sent.")
        #expect(ledger.retriesWithdrawn == [retrying.id], "the retry, not the plain withdrawal")
        #expect(desk.undo(retrying.id) == .nothingWaiting, "no Undo for a tried send")

        #expect(desk.edit(first.id) == .alreadySent(subject: "Re: Q1 roadmap review"))
        #expect(desk.line == "“Re: Q1 roadmap review” was already sent.")
        #expect(ledger.withdrawn == [first.id])
    }

    /// A ledger that can't decide (no such row, or a database error) leaves the send listed:
    /// the next snapshot says what happened, and nothing claims it was taken back.
    @Test func undecidedLeavesTheSendListed() {
        let ledger = FakeLedger()
        ledger.withdrawal = .missing
        ledger.retryWithdrawal = .missing
        let send = Self.counting(28), stalled = Self.send(.stalled, tried: true)
        let desk = Self.desk([send, stalled], ledger: ledger)

        #expect(desk.undo(send.id) == .nothingWaiting)
        #expect(desk.edit(send.id) == .nothingWaiting)
        #expect(desk.edit(stalled.id) == .nothingWaiting)

        #expect(desk.sends == [send, stalled])
        #expect(desk.line == nil, "no “Back in Drafts”")
        #expect(ledger.savedToDrafts.isEmpty)
        #expect(desk.banner(at: Self.t0, outboxOpen: false)?.sendID == send.id, "the banner stays")
    }

    /// Call 8: "Sending…" until the runner is done, then who it went to.
    @Test func sendNowSaysWhoItWentTo() {
        let ledger = FakeLedger()
        let send = Self.counting(28)
        let failing = Self.counting(40, subject: "Hello", to: "Eva Petek")
        let desk = Self.desk([send, failing], ledger: ledger)
        let pressed = Self.t0.addingTimeInterval(3)
        // Send now is given the desk's time, as SendActions does: each list checks the hurried
        // sends' 10 s against it (R22).
        desk.now = { pressed }

        #expect(desk.sendNow(send.id, at: pressed) == .sending)
        #expect(desk.sendNow(failing.id, at: pressed) == .sending)
        #expect(ledger.hurried == [send.id, failing.id])
        #expect(desk.line == "Sending…")
        #expect(desk.banner(at: pressed, outboxOpen: false) == nil, "both due now")

        let stillGoing = WaitingSend(id: send.id, draftID: send.draftID, accountID: send.accountID, subject: send.subject,
                                     firstRecipient: send.firstRecipient, stage: .sending)
        let failed = WaitingSend(id: failing.id, draftID: failing.draftID, accountID: failing.accountID, subject: failing.subject,
                                 firstRecipient: failing.firstRecipient, stage: .failed(reason: "Refused."))
        desk.show([stillGoing, failed])
        #expect(desk.line == "Sending…", "a failure says nothing here: the notice reports it")
        desk.show([failed])
        #expect(desk.line == "Sent to Ana Novak.")
        desk.show([])
        #expect(desk.line == "Sent to Ana Novak.", "a failure dismissed isn't a send done")

        ledger.sendsNow = false
        let started = Self.counting(10)
        desk.show([started])
        #expect(desk.sendNow(started.id, at: pressed) == .nothingWaiting)
    }

    /// R23: the send a draft about to open must go through Edit for: one that would still read
    /// it. A failed send reads it no more.
    @Test func sendForADraft() {
        let draftID = UUID()
        let failed = WaitingSend(id: UUID(), draftID: draftID, accountID: FixtureIDs.work, subject: "Plans", firstRecipient: "Ana Novak",
                                 stage: .failed(reason: "Refused."), tried: true)
        let resent = WaitingSend(id: UUID(), draftID: draftID, accountID: FixtureIDs.work, subject: "Plans", firstRecipient: "Ana Novak",
                                 stage: .counting(until: Self.t0.addingTimeInterval(28)))
        let other = Self.send(.sending)
        let desk = Self.desk([failed, other, resent])

        #expect(desk.send(forDraft: draftID) == resent, "the send of it still to go, not the failed one")
        #expect(desk.send(forDraft: other.draftID) == other, "being sent: Edit says it was already sent")
        #expect(desk.send(forDraft: UUID()) == nil)
        #expect(Self.desk([failed]).send(forDraft: draftID) == nil)
    }

    /// A send this desk withdrew leaves the list without being sent, even when a snapshot
    /// taken before the withdrawal still lists it.
    @Test func withdrawnSendStaysGone() {
        let ledger = FakeLedger()
        let send = Self.counting(28)
        let desk = Self.desk([send], ledger: ledger)
        #expect(desk.sendNow(send.id, at: Self.t0) == .sending)
        ledger.withdrawal = .withdrawn(draftID: send.draftID)
        #expect(desk.undo(send.id) == .backInDrafts)

        desk.show([send])
        #expect(desk.sends.isEmpty, "an older snapshot")
        desk.show([])
        #expect(desk.line == "Back in Drafts. Nothing was sent.")
    }

    @Test func sendAllNowHurriesWhatHasNotBegun() {
        let ledger = FakeLedger()
        let counting = Self.counting(28), due = Self.send(.due)
        let desk = Self.desk([counting, due, Self.send(.stalled, tried: true), Self.send(.sending),
                              Self.send(.failed(reason: "Refused."))],
                             ledger: ledger)

        desk.sendAllNow(at: Self.t0)

        #expect(ledger.hurried == [counting.id, due.id])
    }

    /// Call 9: Undo Send acts on the Outbox's selection while it is open, else on the banner's
    /// send. It never cancels a send the person can't see.
    @Test func undoSendTarget() {
        let first = Self.counting(28), second = Self.counting(55), stalled = Self.send(.stalled, tried: true)
        let desk = Self.desk([first, second, stalled])

        #expect(desk.undoSendTarget(outboxOpen: true, selectedInOutbox: second.id, at: Self.t0) == second.id, "the selection")
        #expect(desk.undoSendTarget(outboxOpen: true, selectedInOutbox: stalled.id, at: Self.t0) == nil, "no Undo for a tried send")
        #expect(desk.undoSendTarget(outboxOpen: true, selectedInOutbox: nil, at: Self.t0) == nil, "the banner is hidden")

        #expect(desk.undoSendTarget(outboxOpen: false, selectedInOutbox: nil, at: Self.t0) == first.id, "the banner's send")
        #expect(desk.undoSendTarget(outboxOpen: false, selectedInOutbox: second.id, at: Self.t0) == first.id,
                "a selection kept from the Outbox isn't on screen")
        #expect(desk.undoSendTarget(outboxOpen: false, selectedInOutbox: nil, at: Self.t0.addingTimeInterval(60)) == nil, "no banner")
    }

    // MARK: The list

    /// R3: a send's stage, from the outbox row.
    @Test func stageFollowsTheSend() throws {
        func listed(_ state: OutboxAction.State, notBefore: Date?, attempts: Int = 0) -> WaitingSend? {
            let action = OutboxAction(id: UUID(), accountID: FixtureIDs.work, kind: .send(draftID: UUID()), origin: .user,
                                      needsApproval: false, approvedAt: nil, state: state, createdAt: Self.t0, modifiedAt: Self.t0,
                                      notBefore: notBefore, attempts: attempts)
            return WaitingSend(action, subject: "", recipients: [], at: Self.t0)
        }
        func stage(_ state: OutboxAction.State, notBefore: Date?, attempts: Int = 0) -> WaitingSend.Stage? {
            listed(state, notBefore: notBefore, attempts: attempts)?.stage
        }
        let later = Self.t0.addingTimeInterval(10)

        #expect(stage(.queued, notBefore: later) == .counting(until: later))
        #expect(stage(.queued, notBefore: Self.t0) == .due)
        #expect(stage(.queued, notBefore: nil) == .due)
        #expect(stage(.running, notBefore: later) == .sending)
        #expect(stage(.queued, notBefore: later, attempts: 1) == .stalled)
        #expect(stage(.failed(reason: "Refused."), notBefore: nil, attempts: 1) == .failed(reason: "Refused."))
        #expect(stage(.done, notBefore: nil) == nil)
        #expect(listed(.running, notBefore: nil, attempts: 1)?.tried == true, "the runner is trying it again")
        #expect(listed(.running, notBefore: nil)?.tried == false, "its first try")
        #expect(listed(.queued, notBefore: later)?.tried == false)

        let send = Self.counting(10)
        #expect(send.stage(at: Self.t0.addingTimeInterval(9)) == .counting(until: later))
        #expect(send.stage(at: later) == .due, "its time is up")
    }

    @Test func subjectAndRecipient() throws {
        let action = OutboxAction(id: UUID(), accountID: FixtureIDs.work, kind: .send(draftID: UUID()), origin: .user,
                                  needsApproval: false, approvedAt: nil, state: .queued, createdAt: Self.t0, modifiedAt: Self.t0)
        let plain = try #require(WaitingSend(action, subject: "", recipients: [EmailAddress(name: nil, address: "eva@example.test")],
                                             at: Self.t0))
        #expect(plain.subject == "(No subject)")
        #expect(plain.firstRecipient == "eva@example.test")
        #expect(WaitingSend(action, subject: "Hi", recipients: [Self.ana], at: Self.t0)?.firstRecipient == "Ana Novak")
    }

    // MARK: Fixture mode

    /// The `sending` launch screen (MainSending.dc.html) lists the mock's send that counts down,
    /// alone, as the mock's Outbox count of 1 says. The banner reads 0:28 at the fixture instant.
    @Test func sendingLaunchListsTheMocksSend() throws {
        let model = try fixtureModel()

        #expect(model.applyLaunch(screen: "sending") == nil)

        #expect(model.navigator.screen == .mail(.allInboxes))
        #expect(model.sendDesk.sends.map(\.subject) == ["Re: Q1 roadmap review"])
        #expect(model.sendDesk.sends.map(\.stage) == [.counting(until: model.now.addingTimeInterval(28))])
        #expect(!model.messages.contains { $0.subject == "Re: Invoice 2026-118" }, "nor the other send's draft")
        let banner = try #require(model.sendDesk.banner(at: model.now, outboxOpen: false))
        #expect(banner.clock == "0:28")
        #expect(banner.about == "Re: Q1 roadmap review, to Ana Novak")
        #expect(banner.moreWaiting == nil)

        let draftID = try #require(model.sendDesk.sends.first?.draftID)
        let index = try #require(model.outbox.firstIndex { $0.id == banner.sendID })
        model.outbox[index].modifiedAt = model.now.addingTimeInterval(1)
        _ = model.applyLaunch(screen: "sending")
        #expect(model.sendDesk.sends.count == 1, "launched again after the send changed, it isn't added twice")
        #expect(model.messages.filter { $0.id == draftID }.count == 1, "nor its draft")
    }

    /// The `send-quit` launch screen (SendQuit.dc.html, R20) lists the mock's one waiting send, as
    /// `sending` does, and quits, so the app asks the mock's question.
    @Test func sendQuitLaunchAsksAboutTheMocksSend() throws {
        let model = try fixtureModel()

        #expect(model.applyLaunch(screen: "send-quit") == .quit)

        #expect(model.navigator.screen == .mail(.allInboxes))
        #expect(model.sendDesk.sends.map(\.subject) == ["Re: Q1 roadmap review"])
        #expect(model.sendDesk.quitDecision(at: model.sendDesk.now(), reason: .person) == .ask(QuitQuestion(
            title: "1 message is still waiting to be sent",
            detail: "“Re: Q1 roadmap review” to Ana Novak sends in 0:28. If you quit now, it is sent the next time Fermata opens.")))
    }

    /// Every other launch screen draws the fixture set as it was: no send, no row, no count. The
    /// screens with sends change no mail list or count but the Outbox's.
    @Test func otherLaunchScreensAddNoSends() throws {
        let plain = try fixtureModel()
        for name in ["sending", "outbox", "send-quit"] {
            let sending = try fixtureModel()
            _ = sending.applyLaunch(screen: name)
            for selection: MailboxSelection in [.allInboxes, .today, .flagged, .drafts, .sent, .account(FixtureIDs.work),
                                                .account(FixtureIDs.sideProject)] {
                #expect(MessageListModel.rows(selection, filter: .all, model: sending).map(\.id)
                            == MessageListModel.rows(selection, filter: .all, model: plain).map(\.id), "\(name), \(selection)")
            }
            let counts = SidebarCounts(model: sending), plainCounts = SidebarCounts(model: plain)
            #expect(counts.outbox == sending.sendDesk.sends.count && plainCounts.outbox == 0, "\(name)")
            let mail: (SidebarCounts) -> [Int] = { [$0.allInboxesUnread, $0.today, $0.flagged, $0.drafts, $0.subscriptions, $0.needsApproval] }
            #expect(mail(counts) == mail(plainCounts), "\(name)")
            #expect(counts.unreadByAccount == plainCounts.unreadByAccount && counts.syncFooter == plainCounts.syncFooter, "\(name)")
        }

        for name in ["mail", "calendar", "subscriptions", "approvals", "compose", "compose-settings", "accounts"] {
            let model = try fixtureModel()
            _ = model.applyLaunch(screen: name)
            #expect(model.sendDesk.sends.isEmpty, "\(name)")
            #expect(model.outbox == plain.outbox && model.messages == plain.messages, "\(name)")
        }
    }

    /// The desk stamps its lines with the clock the banner reads: the fixture instant in fixture
    /// mode, so snapshots never change, and the real time in store mode.
    @Test func deskClockFollowsTheMode() throws {
        let model = try fixtureModel()
        #expect(model.sendDesk.now() == model.now)

        let store = try StoreDesk()
        #expect(abs(store.desk.now().timeIntervalSinceNow) < 5)
    }

    // MARK: With the store

    /// An app model on a real store, with the desk acting through the sync controller.
    struct StoreDesk {
        let test: TestController
        let model: AppModel
        let account: Account
        var store: MailStore { test.controller.store }
        var desk: SendDesk { model.sendDesk }

        init(delay: SendDelay = .tenSeconds) throws {
            test = try TestController()
            account = iCloudAccount()
            try test.controller.store.save(account)
            let preferences = AppPreferences(store: MemoryPreferenceStore())
            preferences.sendDelay = delay
            model = try fixtureModel(preferences: preferences)
            model.syncController = test.controller
            model.apply(try test.controller.store.snapshot())
            send(at: SendDeskTests.t0)
        }

        /// Send is clicked at `date` from now on.
        func send(at date: Date) {
            test.controller.now = { date }
        }

        /// A Compose window on a new draft to Ana Novak.
        func compose(subject: String = "Re: Q1 roadmap review") throws -> ComposeModel {
            let draft = Draft(id: UUID(), accountID: account.id, messageIDHeader: "<\(UUID())@icloud.test>", to: [SendDeskTests.ana],
                              cc: [], bcc: [], subject: subject, html: "", plainText: "Hi Ana", attachments: [], inReplyTo: nil,
                              references: [], modifiedAt: SendDeskTests.t0)
            try store.save(draft)
            return try reopen(draft.id)
        }

        /// The draft in a Compose window, as Edit opens it.
        func reopen(_ id: Draft.ID) throws -> ComposeModel {
            let draft = try #require(try store.draft(id))
            return ComposeModel(draft: draft, text: NSAttributedString(string: draft.plainText),
                                writer: { (html: $0.string, plainText: $0.string) }, model: model)
        }

        /// The sends in the store's outbox, in queue order.
        func sends() throws -> [OutboxAction] {
            try store.outbox(account: account.id).filter { if case .send = $0.kind { true } else { false } }
        }

        /// The desk lists the store's sends as they are at `now`, as each snapshot does.
        func show(at now: Date) throws {
            let store = store
            desk.show(WaitingSend.list(try store.snapshot(), at: now) { try? store.draft($0) })
        }
    }

    /// RF-S3: Edit, then Send from the reopened draft queues one send, which waits the delay
    /// set at that moment.
    @Test func editThenSendQueuesOne() throws {
        let setup = try StoreDesk()
        #expect(try setup.compose().send())
        let first = try #require(try setup.sends().first)
        guard case .send(let draftID) = first.kind else {
            Issue.record("expected a send, got \(first.kind)")
            return
        }
        try setup.show(at: first.createdAt)
        setup.model.preferences.sendDelay = .thirtySeconds

        #expect(setup.desk.edit(first.id) == .editing(draftID))
        #expect(try setup.sends().isEmpty, "Edit withdrew it")
        #expect(try setup.store.draft(draftID) != nil)
        setup.send(at: Self.t0.addingTimeInterval(20))
        #expect(try setup.reopen(draftID).send())

        let queued = try setup.sends()
        #expect(queued.map(\.kind) == [.send(draftID: draftID)], "one send")
        let again = try #require(queued.first)
        #expect(again.id != first.id)
        #expect(again.notBefore == Self.t0.addingTimeInterval(50), "30 s from the second Send")
    }

    /// Spec section 14, "Checks before sending": they run again when an edited message is sent.
    @Test func sendRunsTheChecksAgain() throws {
        let setup = try StoreDesk()
        #expect(try setup.compose().send())
        let first = try #require(try setup.sends().first)
        try setup.show(at: first.createdAt)
        guard case .editing(let draftID) = setup.desk.edit(first.id) else {
            Issue.record("Edit should win before the send begins")
            return
        }

        let reopened = try setup.reopen(draftID)
        reopened.to = []
        #expect(!reopened.send())

        #expect(reopened.sendProblem == "Add at least one recipient.")
        #expect(try setup.sends().isEmpty)
    }

    /// RF-S7: a message already waiting keeps its time; the new delay applies from the next Send.
    @Test func delayChangeKeepsWaitingTime() throws {
        let setup = try StoreDesk(delay: .tenSeconds)
        #expect(try setup.compose().send())
        let waiting = try #require(try setup.sends().first)
        let t0 = waiting.createdAt

        setup.model.preferences.sendDelay = .twoMinutes
        try setup.show(at: t0)
        #expect(setup.desk.banner(at: t0, outboxOpen: false)?.clock == "0:10")

        setup.send(at: t0.addingTimeInterval(5))
        #expect(try setup.compose(subject: "Next").send())
        let next = try #require(try setup.sends().first { $0.id != waiting.id })
        try setup.show(at: next.createdAt)
        let listed = try #require(setup.desk.sends.first { $0.id == next.id })
        guard case .counting(let until) = listed.stage else {
            Issue.record("expected the next send to count, got \(listed.stage)")
            return
        }
        #expect(SendDesk.clock(until.timeIntervalSince(next.createdAt)) == "2:00")
        #expect(setup.desk.sends.first { $0.id == waiting.id }?.stage == .counting(until: t0.addingTimeInterval(10)))
    }

    @Test func offShowsNoBanner() throws {
        let setup = try StoreDesk(delay: .off)
        #expect(try setup.compose().send())
        let send = try #require(try setup.sends().first)
        #expect(send.notBefore == send.createdAt, "due at once")

        try setup.show(at: send.createdAt)

        #expect(setup.desk.sends.map(\.stage) == [.due])
        #expect(setup.desk.banner(at: send.createdAt, outboxOpen: false) == nil)
    }

    /// Plan call 3: Undo saves the draft to the server's Drafts, as closing Compose does.
    @Test func storeUndoPutsTheDraftBackInDrafts() throws {
        let setup = try StoreDesk()
        #expect(try setup.compose().send())
        let send = try #require(try setup.sends().first)
        guard case .send(let draftID) = send.kind else {
            Issue.record("expected a send, got \(send.kind)")
            return
        }
        try setup.show(at: send.createdAt)

        #expect(setup.desk.undo(send.id) == .backInDrafts)

        #expect(try setup.store.outbox(account: setup.account.id).map(\.kind) == [.saveDraft(draftID: draftID)])
        #expect(try setup.store.draft(draftID) != nil)
        #expect(setup.desk.undo(send.id) == .nothingWaiting, "gone from the list")
    }

    /// The store refuses a second live send for a draft. Compose then stays open and says so,
    /// rather than closing as if the message had gone.
    @Test func refusedSendKeepsComposeOpen() throws {
        let setup = try StoreDesk()
        let compose = try setup.compose()
        #expect(compose.send())
        let waiting = try #require(try setup.sends().first)
        let draftID = try #require(compose.draftID)
        let again = try setup.reopen(draftID)

        #expect(!again.send())

        #expect(again.sendProblem == "Couldn't send this message. It may already be waiting in the Outbox.")
        #expect(try setup.sends().map(\.id) == [waiting.id], "still one send")
        again.close()
        #expect(try setup.store.outbox(account: setup.account.id).last?.kind == .saveDraft(draftID: draftID),
                "the window is still open: closing it saves the draft")
    }

    @Test func storeSendNowMakesItDue() throws {
        let setup = try StoreDesk(delay: .twoMinutes)
        #expect(try setup.compose().send())
        let send = try #require(try setup.sends().first)
        try setup.show(at: send.createdAt)
        let pressed = send.createdAt.addingTimeInterval(5)

        #expect(setup.desk.sendNow(send.id, at: pressed) == .sending)
        #expect(setup.desk.sendNow(send.id, at: pressed.addingTimeInterval(1)) == .sending, "pressed twice: still one send")

        #expect(try setup.sends().map(\.notBefore) == [pressed])
        try setup.show(at: pressed)
        #expect(setup.desk.sends.map(\.stage) == [.due])
    }

    // MARK: Fixture mode

    /// Plan call 13: an approved agent send waits the delay set at the moment it is approved.
    @Test func approvedAgentSendWaits() throws {
        let preferences = AppPreferences(store: MemoryPreferenceStore())
        preferences.sendDelay = .thirtySeconds
        let model = try fixtureModel(preferences: preferences)
        let approvals = ApprovalsModel(model: model)
        let draft = try #require(approvals.items.first { $0.kindLabel == "Draft reply" }).id
        #expect(model.sendDesk.sends.isEmpty, "nothing waits before approval")

        approvals.approve(draft)

        let listed = try #require(model.sendDesk.sends.first)
        #expect(model.sendDesk.sends.count == 1)
        #expect(listed.id == draft)
        #expect(listed.subject == "Re: Contract draft v3")
        #expect(listed.firstRecipient == "Hana Kos")
        #expect(listed.accountID == FixtureIDs.work)
        #expect(listed.stage == .counting(until: model.now.addingTimeInterval(30)))
        #expect(model.sendDesk.banner(at: model.now, outboxOpen: false)?.clock == "0:30")
    }

    /// Plan call 15: in fixture mode Undo and Send now act on the fixture outbox.
    @Test func fixtureOutboxDecides() throws {
        let model = try fixtureModel()
        let approvals = ApprovalsModel(model: model)
        let draft = try #require(approvals.items.first { $0.kindLabel == "Draft reply" }).id
        let desk = model.sendDesk

        approvals.approve(draft)
        #expect(desk.undo(draft) == .backInDrafts)
        #expect(desk.line == "Back in Drafts. Nothing was sent.")
        #expect(!model.outbox.contains { $0.id == draft })
        #expect(desk.sends.isEmpty)
        #expect(desk.undo(draft) == .nothingWaiting)

        let other = try fixtureModel()
        let otherApprovals = ApprovalsModel(model: other)
        otherApprovals.approve(draft)
        #expect(other.sendDesk.sendNow(draft, at: other.now) == .sending)
        #expect(other.sendDesk.line == "Sent to Hana Kos.")
        #expect(other.sendDesk.sends.isEmpty)
        #expect(!other.outbox.contains { $0.id == draft })
    }
}
