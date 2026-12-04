import FermataCore
import Foundation
import Testing
@testable import FermataScreens

/// Send delay, task 6: what quitting, launch and wake do with waiting sends, decided without the
/// app (spec section 14; owner's answers 2, 3 and 5). Every time is passed in or injected.
struct SendDeskTimingTests {
    typealias FakeLedger = SendDeskTests.FakeLedger
    static let t0 = SendDeskTests.t0

    static func send(_ stage: WaitingSend.Stage, subject: String = "Re: Q1 roadmap review", to recipient: String = "Ana Novak",
                     tried: Bool = false) -> WaitingSend {
        SendDeskTests.send(stage, subject: subject, to: recipient, tried: tried)
    }

    static func counting(_ seconds: TimeInterval, subject: String = "Re: Q1 roadmap review", to recipient: String = "Ana Novak") -> WaitingSend {
        SendDeskTests.counting(seconds, subject: subject, to: recipient)
    }

    static func desk(_ sends: [WaitingSend], ledger: FakeLedger = FakeLedger()) -> SendDesk {
        SendDeskTests.desk(sends, ledger: ledger)
    }

    /// The same send, at a later stage.
    static func again(_ send: WaitingSend, _ stage: WaitingSend.Stage) -> WaitingSend {
        WaitingSend(id: send.id, draftID: send.draftID, accountID: send.accountID, subject: send.subject,
                    firstRecipient: send.firstRecipient, stage: stage, tried: send.tried)
    }

    // MARK: Quitting

    @Test func noWaitingSendQuits() {
        #expect(Self.desk([]).quitDecision(at: Self.t0, reason: .person) == .quit)
        let notWaiting = Self.desk([Self.send(.sending), Self.send(.failed(reason: "Refused."))])
        #expect(notWaiting.quitDecision(at: Self.t0, reason: .person) == .quit, "being sent, or failed: the notice reports it")
    }

    /// Spec section 14: a logout, restart or shutdown never asks; it counts as Quit.
    @Test func logoutNeverAsks() {
        let ledger = FakeLedger()
        let desk = Self.desk([Self.counting(28), Self.send(.due)], ledger: ledger)

        #expect(desk.quitDecision(at: Self.t0, reason: .logoutOrShutdown) == .quit)
        #expect(ledger.hurried.isEmpty && ledger.withdrawn.isEmpty, "the sends stay queued")
    }

    @Test func asksWithTheMockText() {
        let first = Self.counting(28)
        let one = Self.desk([first])
        #expect(one.quitDecision(at: Self.t0, reason: .person) == .ask(QuitQuestion(
            title: "1 message is still waiting to be sent",
            detail: "“Re: Q1 roadmap review” to Ana Novak sends in 0:28. If you quit now, it is sent the next time Fermata opens.")))
        #expect(one.quitDecision(at: Self.t0.addingTimeInterval(0.5), reason: .person) == .ask(QuitQuestion(
            title: "1 message is still waiting to be sent",
            detail: "“Re: Q1 roadmap review” to Ana Novak sends in 0:28. If you quit now, it is sent the next time Fermata opens.")),
                "the banner's clock, rounded up")

        let two = Self.desk([Self.send(.stalled, subject: "Re: Invoice 2026-118", to: "Eva Petek", tried: true), first,
                             Self.counting(55, subject: "Invoice", to: "Eva Petek")])
        #expect(two.quitDecision(at: Self.t0, reason: .person) == .ask(QuitQuestion(
            title: "2 messages are still waiting to be sent",
            detail: "“Re: Q1 roadmap review” to Ana Novak sends in 0:28, and 1 more waiting. "
                + "If you quit now, they are sent the next time Fermata opens.")),
                "names the first waiting send; a stalled send isn't counted")
    }

    /// Owner's answer 3: a send whose time is up but that hasn't begun to go asks too.
    @Test func dueButNotSentAsks() {
        let waitingForAConnection = QuitDecision.ask(QuitQuestion(
            title: "1 message is still waiting to be sent",
            detail: "“Re: Q1 roadmap review” to Ana Novak is waiting for a connection. "
                + "If you quit now, it is sent the next time Fermata opens."))
        #expect(Self.desk([Self.send(.due)]).quitDecision(at: Self.t0, reason: .person) == waitingForAConnection)
        #expect(Self.desk([Self.counting(28)]).quitDecision(at: Self.t0.addingTimeInterval(28), reason: .person)
                == waitingForAConnection, "its count ran out")

        let both = Self.desk([Self.send(.due), Self.counting(28, subject: "Invoice", to: "Eva Petek")])
        #expect(both.quitDecision(at: Self.t0, reason: .person) == .ask(QuitQuestion(
            title: "2 messages are still waiting to be sent",
            detail: "“Re: Q1 roadmap review” to Ana Novak is waiting for a connection, and 1 more waiting. "
                + "If you quit now, they are sent the next time Fermata opens.")))

        #expect(Self.desk([Self.send(.stalled, tried: true)]).quitDecision(at: Self.t0, reason: .person) == .quit,
                "a send that keeps failing doesn't ask: the notice reports it")
    }

    @Test func answers() {
        let ledger = FakeLedger()
        let counting = Self.counting(28), due = Self.send(.due)
        let others = [Self.send(.sending), Self.send(.stalled, tried: true), Self.send(.failed(reason: "Refused."))]
        let desk = Self.desk([counting, due] + others, ledger: ledger)

        #expect(desk.answer(.dontQuit, at: Self.t0) == .stay)
        #expect(desk.answer(.quit, at: Self.t0) == .quitNow)
        #expect(ledger.hurried.isEmpty && ledger.withdrawn.isEmpty && ledger.retriesWithdrawn.isEmpty, "Quit leaves them queued")
        #expect(desk.sends == [counting, due] + others)

        #expect(desk.answer(.sendNowAndQuit, at: Self.t0) == .waitThenQuit(deadline: Self.t0.addingTimeInterval(10)))
        #expect(ledger.hurried == [counting.id, due.id], "every waiting send is due now")
        #expect(SendDesk.quitWait == 10)
    }

    /// RF-S5: Send Now and Quit quits once each send is done or failed.
    @Test func readyToQuitWhenEachIsDoneOrFailed() {
        let counting = Self.counting(28), due = Self.send(.due), sending = Self.send(.sending)
        let stalled = Self.send(.stalled, subject: "Re: Invoice 2026-118", to: "Eva Petek", tried: true)
        let desk = Self.desk([counting, due, sending, stalled])
        #expect(desk.readyToQuit(at: Self.t0), "nothing asked to wait")

        _ = desk.answer(.sendNowAndQuit, at: Self.t0)
        let soon = Self.t0.addingTimeInterval(2)
        #expect(!desk.readyToQuit(at: soon))

        desk.show([Self.again(counting, .sending), Self.again(due, .sending), sending, stalled])
        #expect(!desk.readyToQuit(at: soon), "still going")
        desk.show([Self.again(due, .sending), stalled])
        #expect(!desk.readyToQuit(at: soon), "one done, one still going")
        desk.show([Self.again(due, .failed(reason: "Refused.")), stalled])
        #expect(desk.readyToQuit(at: soon), "done, done and failed; the stalled send was never waited for")
    }

    /// R19: while Send Now and Quit waits, the question's place counts the sends it waits for.
    @Test func sendingBeforeQuitCountsTheSendsWaitedFor() {
        let one = Self.desk([Self.counting(28), Self.send(.stalled, tried: true)])
        #expect(one.sendingBeforeQuit == nil, "before the answer")
        _ = one.answer(.sendNowAndQuit, at: Self.t0)
        #expect(one.sendingBeforeQuit == "Sending 1 message…", "the stalled send isn't waited for")

        let two = Self.desk([Self.counting(28), Self.send(.sending), Self.send(.failed(reason: "Refused."))])
        _ = two.answer(.sendNowAndQuit, at: Self.t0)
        #expect(two.sendingBeforeQuit == "Sending 2 messages…", "one counting, one being sent")

        let none = Self.desk([Self.send(.stalled, tried: true)])
        _ = none.answer(.sendNowAndQuit, at: Self.t0)
        #expect(none.sendingBeforeQuit == nil, "nothing to wait for")

        let stays = Self.desk([Self.counting(28)])
        _ = stays.answer(.dontQuit, at: Self.t0)
        _ = stays.answer(.quit, at: Self.t0)
        #expect(stays.sendingBeforeQuit == nil, "Don’t Quit and Quit wait for nothing")
    }

    /// RF-S5: without a network, Send Now and Quit doesn't hang. A send the runner tried and put
    /// back isn't done: the quit waits for the deadline.
    @Test func readyToQuitAtTheDeadline() {
        let offline = Self.counting(28)
        let desk = Self.desk([offline])
        guard case .waitThenQuit(let deadline) = desk.answer(.sendNowAndQuit, at: Self.t0) else {
            Issue.record("Send Now and Quit should wait")
            return
        }
        desk.show([Self.again(offline, .due)])
        #expect(!desk.readyToQuit(at: deadline.addingTimeInterval(-0.1)))
        #expect(desk.readyToQuit(at: deadline))

        let tried = Self.counting(28)
        let other = Self.desk([tried])
        _ = other.answer(.sendNowAndQuit, at: Self.t0)
        other.show([Self.again(tried, .stalled)])
        #expect(!other.readyToQuit(at: Self.t0.addingTimeInterval(5)), "put back as stalled: not done yet")
        #expect(other.readyToQuit(at: Self.t0.addingTimeInterval(10)))
    }

    // MARK: The notices

    /// A send whose time passed while Fermata was closed is reported once it is done.
    @Test func reopenNotice() {
        let ledger = FakeLedger()
        let desk = SendDesk(ledger: ledger)
        let overdue = Self.counting(-30), interrupted = Self.send(.stalled, tried: true), claimed = Self.send(.sending)
        let later = Self.counting(20, subject: "Invoice", to: "Eva Petek")
        desk.didLaunch(at: Self.t0)

        desk.show([overdue, interrupted, claimed, later])
        #expect(desk.notice == nil, "none is done yet")
        desk.show([Self.again(interrupted, .sending), claimed, later])
        #expect(desk.notice == "1 message was sent when Fermata reopened.")
        desk.show([claimed, later])
        #expect(desk.notice == "2 messages were sent when Fermata reopened.")
        desk.show([later])
        #expect(desk.notice == "3 messages were sent when Fermata reopened.")
        desk.show([])
        #expect(desk.notice == "3 messages were sent when Fermata reopened.", "its time hadn't passed at launch")
    }

    /// Only a send that ends done counts: not one that fails, one taken back, or one first
    /// listed after the launch's first list.
    @Test func reopenNoticeCountsOnlyWhatWasSent() {
        let failing = Self.send(.due)
        let failed = Self.desk([])
        failed.didLaunch(at: Self.t0)
        failed.show([failing])
        failed.show([Self.again(failing, .failed(reason: "Refused."))])
        failed.show([])
        #expect(failed.notice == nil, "the failure notice reports it; dismissing it sends nothing")

        let ledger = FakeLedger()
        let undone = Self.send(.due)
        let taken = SendDesk(ledger: ledger)
        taken.didLaunch(at: Self.t0)
        taken.show([undone])
        ledger.withdrawal = .withdrawn(draftID: undone.draftID)
        #expect(taken.undo(undone.id) == .backInDrafts)
        taken.show([])
        #expect(taken.notice == nil, "Undo won: nothing was sent")

        let late = SendDesk(ledger: FakeLedger())
        late.didLaunch(at: Self.t0)
        late.show([])
        late.show([Self.send(.due)])
        late.show([])
        #expect(late.notice == nil, "not in the first list")
    }

    /// RF-S6: a send that fell due while the Mac was asleep is reported once, after the wake.
    @Test func wakeNotice() {
        let slept = Self.t0, woke = Self.t0.addingTimeInterval(3600)
        let before = Self.counting(-5), atSleep = Self.counting(0)
        let during = Self.counting(60, subject: "Invoice", to: "Eva Petek"), atWake = Self.counting(3600)
        let after = Self.counting(3630)
        let desk = Self.desk([before, atSleep, during, atWake, after])

        desk.willSleep(at: slept)
        desk.didWake(at: woke)
        desk.show([before, atSleep, Self.again(during, .sending), atWake, after])
        #expect(desk.notice == nil)
        desk.show([Self.again(atWake, .sending), after])
        #expect(desk.notice == "1 message was sent when your Mac woke.", "due before the sleep isn't counted")
        desk.show([after])
        #expect(desk.notice == "2 messages were sent when your Mac woke.")
        desk.show([])
        #expect(desk.notice == "2 messages were sent when your Mac woke.", "due after the wake isn't counted")

        desk.dismissNotice()
        desk.didLaunch(at: woke.addingTimeInterval(60))
        desk.show([during, atWake])
        desk.show([])
        #expect(desk.notice == nil, "counted once: not again at the next launch")
    }

    /// Owner's answer 5: a notice stays until it is clicked away, and then the next send counts
    /// from one. A wake adds its own sentence; the reopen count stays (R14).
    @Test func noticeStaysUntilDismissed() {
        let first = Self.send(.due), second = Self.send(.stalled, tried: true)
        let desk = SendDesk(ledger: FakeLedger())
        desk.now = { Self.t0 }
        desk.didLaunch(at: Self.t0)
        desk.show([first, second])
        desk.show([second])
        #expect(desk.notice == "1 message was sent when Fermata reopened.")

        desk.now = { Self.t0.addingTimeInterval(3600) }
        desk.show([second, Self.counting(7200)])
        #expect(desk.notice == "1 message was sent when Fermata reopened.", "no time limit")

        desk.dismissNotice()
        #expect(desk.notice == nil)
        let asleep = Self.counting(4000)
        desk.show([asleep])
        #expect(desk.notice == "1 message was sent when Fermata reopened.", "a new count")

        desk.willSleep(at: Self.t0.addingTimeInterval(3900))
        desk.didWake(at: Self.t0.addingTimeInterval(4100))
        desk.show([])
        #expect(desk.notice == "1 message was sent when Fermata reopened. 1 message was sent when your Mac woke.",
                "the reopen count stays")
    }

    /// R14: Fermata reopens offline with a send due, and the lid closes while another counts
    /// down. Both go after the wake, so both are counted there.
    @Test func overdueSendStillWaitingAtAWakeCountsAsWoke() {
        let offline = Self.send(.due), asleep = Self.counting(60)
        let desk = SendDesk(ledger: FakeLedger())
        desk.didLaunch(at: Self.t0)
        desk.show([offline, asleep])
        desk.willSleep(at: Self.t0.addingTimeInterval(30))
        desk.didWake(at: Self.t0.addingTimeInterval(90))
        desk.show([])
        #expect(desk.notice == "2 messages were sent when your Mac woke.")
    }

    /// Owner's answer 5: a line that settles an action goes after 4 seconds.
    @Test func actionLineGoesAfterFourSeconds() {
        let ledger = FakeLedger()
        let undone = Self.counting(28), late = Self.counting(40)
        ledger.withdrawal = .withdrawn(draftID: undone.draftID)
        let desk = Self.desk([undone, late], ledger: ledger)
        desk.now = { Self.t0 }

        #expect(desk.undo(undone.id) == .backInDrafts)
        #expect(desk.line(at: Self.t0.addingTimeInterval(3.9)) == "Back in Drafts. Nothing was sent.")
        #expect(desk.line(at: Self.t0.addingTimeInterval(4)) == nil)
        #expect(desk.line == "Back in Drafts. Nothing was sent.", "still readable")

        let pressed = Self.t0.addingTimeInterval(10)
        desk.now = { pressed }
        ledger.withdrawal = .started
        #expect(desk.undo(late.id) == .alreadySent(subject: "Re: Q1 roadmap review"))
        #expect(desk.line(at: pressed.addingTimeInterval(3.9)) == "“Re: Q1 roadmap review” was already sent.")
        #expect(desk.line(at: pressed.addingTimeInterval(4)) == nil)
        #expect(SendDesk.lineLasts == 4)
    }

    /// The foot of the main window shows each part that has something to say, the line too while
    /// a send counts down: "was already sent" or "Sending…" must not wait for the banner to go.
    @Test func footShowsTheLineWithTheBanner() {
        let ledger = FakeLedger()
        let undone = Self.counting(28), waiting = Self.counting(40, subject: "Invoice", to: "Eva Petek")
        ledger.withdrawal = .withdrawn(draftID: undone.draftID)
        let desk = Self.desk([undone, waiting], ledger: ledger)
        desk.now = { Self.t0 }
        #expect(desk.foot(at: Self.t0, outboxOpen: false)
                    == SendFoot(banner: desk.banner(at: Self.t0, outboxOpen: false), line: nil, notice: nil))

        #expect(desk.undo(undone.id) == .backInDrafts)

        let foot = desk.foot(at: Self.t0.addingTimeInterval(1), outboxOpen: false)
        #expect(foot.banner?.sendID == waiting.id)
        #expect(foot.line == "Back in Drafts. Nothing was sent.", "the line shows with the banner")
        #expect(foot.notice == nil)
        #expect(desk.foot(at: Self.t0.addingTimeInterval(1), outboxOpen: true).banner == nil, "the Outbox shows the same controls")

        #expect(desk.sendNow(waiting.id, at: Self.t0.addingTimeInterval(2)) == .sending)
        let later = Self.counting(60, subject: "Later", to: "Luka Zupan")
        desk.show([Self.again(waiting, .sending), later])
        #expect(desk.foot(at: Self.t0.addingTimeInterval(3), outboxOpen: false)
                    == SendFoot(banner: desk.banner(at: Self.t0.addingTimeInterval(3), outboxOpen: false), line: "Sending…", notice: nil))

        desk.didLaunch(at: Self.t0)
        desk.show([Self.send(.due)])
        desk.show([])
        #expect(desk.foot(at: Self.t0.addingTimeInterval(4), outboxOpen: false).notice == "1 message was sent when Fermata reopened.")
    }

    /// The foot of the main window ticks only while something there waits on the clock: on each
    /// second a counting send's clock turns, at its 0:00, and when a line's 4 seconds end.
    @Test func ticksOnlyWhileTheClockMatters() {
        let ledger = FakeLedger()
        let first = Self.counting(2.5)
        let desk = Self.desk([first, Self.send(.stalled, tried: true), Self.send(.due), Self.send(.sending)], ledger: ledger)

        let ticks = desk.ticks(after: Self.t0, outboxOpen: false)
        #expect(ticks == [0.5, 1.5, 2.5].map { Self.t0.addingTimeInterval($0) })
        #expect(ticks.map { desk.banner(at: $0, outboxOpen: false)?.clock } == ["0:02", "0:01", nil], "the clock turns on each")
        #expect(desk.ticks(after: Self.t0.addingTimeInterval(2.5), outboxOpen: false).isEmpty, "the banner has gone")
        #expect(desk.ticks(after: Self.t0, outboxOpen: true).isEmpty, "no banner while the Outbox is open")

        let second = Self.counting(4)
        desk.show([first, second])
        #expect(desk.ticks(after: Self.t0, outboxOpen: false) == [0.5, 1, 1.5, 2, 2.5, 3, 4].map { Self.t0.addingTimeInterval($0) },
                "the next send's clock runs on after the first has gone")

        desk.now = { Self.t0 }
        ledger.withdrawal = .withdrawn(draftID: first.draftID)
        #expect(desk.undo(first.id) == .backInDrafts)
        desk.show([])
        #expect(desk.ticks(after: Self.t0.addingTimeInterval(1), outboxOpen: false) == [Self.t0.addingTimeInterval(4)],
                "the line's end")
        #expect(desk.ticks(after: Self.t0.addingTimeInterval(4), outboxOpen: false).isEmpty)

        let hurried = Self.counting(28)
        desk.show([hurried])
        #expect(desk.sendNow(hurried.id, at: Self.t0) == .sending)
        #expect(desk.ticks(after: Self.t0, outboxOpen: false) == [Self.t0.addingTimeInterval(SendDesk.quitWait)],
                "“Sending…” waits on the send, and ends if the runner hasn't taken it in 10 seconds (R22)")
        desk.show([Self.again(hurried, .sending)])
        #expect(desk.ticks(after: Self.t0, outboxOpen: false).isEmpty, "taken: it waits on the send, not the clock")
    }

    /// The Outbox's clock (task 9): each second a counting send's clock turns, and its 0:00, while
    /// the Outbox is open and the banner hides.
    @Test func clockTicksForTheOutbox() {
        let desk = Self.desk([Self.counting(2.5), Self.send(.stalled, tried: true), Self.send(.due), Self.counting(4)])

        #expect(desk.clockTicks(after: Self.t0) == [0.5, 1, 1.5, 2, 2.5, 3, 4].map { Self.t0.addingTimeInterval($0) })
        #expect(desk.ticks(after: Self.t0, outboxOpen: true).isEmpty, "the banner's ticks stop")
        #expect(desk.clockTicks(after: Self.t0.addingTimeInterval(4)).isEmpty, "every clock at 0:00")
    }

    /// Plan call 8: "Sending…" stays until the send settles. The line that settles it goes 4
    /// seconds after it changes; a failure or a withdrawal ends "Sending…" too.
    @Test func sendingStaysUntilTheSendSettles() {
        let hurried = Self.counting(28)
        let desk = Self.desk([hurried])
        let pressed = Self.t0.addingTimeInterval(5)
        desk.now = { pressed }
        #expect(desk.sendNow(hurried.id, at: pressed) == .sending)

        desk.show([Self.again(hurried, .sending)])
        #expect(desk.line(at: pressed.addingTimeInterval(10)) == "Sending…", "still listed")

        let landed = pressed.addingTimeInterval(12)
        desk.now = { landed }
        desk.show([])
        #expect(desk.line(at: landed) == "Sent to Ana Novak.")
        #expect(desk.line(at: landed.addingTimeInterval(3.9)) == "Sent to Ana Novak.")
        #expect(desk.line(at: landed.addingTimeInterval(4)) == nil)

        let failing = Self.counting(28)
        let failed = Self.desk([failing])
        failed.now = { pressed }
        #expect(failed.sendNow(failing.id, at: pressed) == .sending)
        failed.show([Self.again(failing, .failed(reason: "Refused."))])
        #expect(failed.line(at: pressed.addingTimeInterval(1)) == nil, "failed: the failure notice reports it")

        let ledger = FakeLedger()
        let edited = Self.counting(28)
        let withdrawn = Self.desk([edited], ledger: ledger)
        withdrawn.now = { pressed }
        #expect(withdrawn.sendNow(edited.id, at: pressed) == .sending)
        ledger.withdrawal = .withdrawn(draftID: edited.draftID)
        #expect(withdrawn.edit(edited.id) == .editing(edited.draftID))
        #expect(withdrawn.line(at: pressed.addingTimeInterval(1)) == nil, "Edit took it back")
    }

    /// R22: Send now offline. The runner takes the send, can't get through and puts it back to
    /// be tried again. That settles "Sending…" as a failure does: the Outbox says "Couldn’t send
    /// yet. Trying again", and the foot says nothing more.
    @Test func sendingEndsWhenTheHurriedSendStalls() {
        let offline = Self.counting(28)
        let desk = Self.desk([offline])
        let pressed = Self.t0.addingTimeInterval(5)
        desk.now = { pressed }
        #expect(desk.sendNow(offline.id, at: pressed) == .sending)
        desk.show([Self.again(offline, .sending)])
        #expect(desk.line(at: pressed.addingTimeInterval(1)) == "Sending…")

        let putBack = pressed.addingTimeInterval(2)
        desk.now = { putBack }
        desk.show([Self.again(offline, .stalled)])
        #expect(desk.line(at: putBack) == nil, "tried and put back: the Outbox says so")
        #expect(desk.ticks(after: putBack, outboxOpen: false).isEmpty)

        let retried = pressed.addingTimeInterval(90)
        desk.now = { retried }
        desk.show([])
        #expect(desk.line(at: retried) == nil, "a retry that goes later says nothing here")
    }

    /// R22: Send now while the account's runner is stopped (waiting for sign-in, say). The send
    /// stays due and is never taken. "Sending…" ends `quitWait` after Send now, with no line, and
    /// the foot ticks at that moment so it is redrawn.
    @Test func sendingEndsWhenTheHurriedSendCantStart() {
        let stuck = Self.counting(28)
        let desk = Self.desk([stuck])
        let pressed = Self.t0.addingTimeInterval(5)
        desk.now = { pressed }
        #expect(desk.sendNow(stuck.id, at: pressed) == .sending)

        let deadline = pressed.addingTimeInterval(SendDesk.quitWait)
        #expect(desk.ticks(after: pressed, outboxOpen: false) == [deadline], "the foot looks again when “Sending…” can end")
        #expect(desk.line(at: deadline.addingTimeInterval(-0.1)) == "Sending…")
        #expect(desk.line(at: deadline) == nil, "never taken: it ends with no line")
        #expect(desk.ticks(after: deadline, outboxOpen: false).isEmpty)

        let later = deadline.addingTimeInterval(50)
        desk.now = { later }
        desk.show([Self.again(stuck, .due)])
        #expect(desk.line(at: later) == nil)
        desk.show([Self.again(stuck, .sending)])
        #expect(desk.line(at: later) == nil, "taken after its 10 seconds: “Sending…” doesn't come back")
        desk.show([])
        #expect(desk.line(at: later) == nil, "nor a line long after Send now")

        // Taken in time, it keeps "Sending…" past the 10 seconds, however slow the server.
        let slow = Self.counting(28)
        let taken = Self.desk([slow])
        taken.now = { pressed }
        #expect(taken.sendNow(slow.id, at: pressed) == .sending)
        taken.now = { pressed.addingTimeInterval(1) }
        taken.show([Self.again(slow, .sending)])
        #expect(taken.ticks(after: pressed.addingTimeInterval(1), outboxOpen: false).isEmpty, "it waits on the send now")
        #expect(taken.line(at: deadline.addingTimeInterval(30)) == "Sending…")
    }
}
