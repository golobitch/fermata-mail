import AppKit
import FermataCore
import Foundation
import Testing
@testable import Fermata
@testable import FermataScreens

/// Send delay, task 10: quitting with a message waiting, logout, sleep and wake (spec section 14,
/// SendQuit.dc.html). The flow runs on an injected clock and timer and records its replies, so no
/// test calls NSApp or waits on the clock.
struct QuitTests {
    static let t0 = Date(timeIntervalSinceReferenceDate: 817_000_000)
    static let question = QuitQuestion(
        title: "1 message is still waiting to be sent",
        detail: "“Re: Q1 roadmap review” to Ana Novak sends in 0:28. If you quit now, it is sent the next time Fermata opens.")

    /// Makes a send due and leaves it listed, as the store does until the runner has sent it.
    final class Ledger: SendLedger {
        private(set) var hurried: [OutboxAction.ID] = []

        func withdraw(_ id: OutboxAction.ID) -> SendWithdrawal { .missing }
        func withdrawRetry(_ id: OutboxAction.ID) -> SendWithdrawal { .missing }
        func saveToDrafts(_ draft: Draft.ID) {}

        func sendNow(_ id: OutboxAction.ID, at now: Date) -> Bool {
            hurried.append(id)
            return true
        }
    }

    /// Answers the question as the test says, and remembers what it showed.
    final class Asker: QuitAsking {
        let answer: QuitAnswer
        private(set) var questions: [QuitQuestion] = []
        private(set) var sending: [String] = []

        init(_ answer: QuitAnswer) {
            self.answer = answer
        }

        func ask(_ question: QuitQuestion) -> QuitAnswer {
            questions.append(question)
            return answer
        }

        func showSending(_ text: String) {
            sending.append(text)
        }
    }

    /// A flow on its own clock. Its timer is the test's: the test keeps the check and calls it.
    final class Harness {
        var clock = QuitTests.t0
        let desk: SendDesk
        let ledger = Ledger()
        let asker: Asker
        private(set) var replies: [Bool] = []
        private(set) var check: (@MainActor () -> Void)?
        private(set) lazy var flow = QuitFlow(desk: desk, asking: asker, now: { [unowned self] in clock },
                                              reply: { [unowned self] in replies.append($0) },
                                              startChecking: { [unowned self] check in
                                                  self.check = check
                                                  return nil
                                              })

        init(answer: QuitAnswer, sends: [WaitingSend] = [QuitTests.counting]) {
            desk = SendDesk(ledger: ledger)
            desk.show(sends)
            asker = Asker(answer)
        }
    }

    /// Counts the runners' wake-ups.
    final class Wakes {
        var count = 0
    }

    static let counting = WaitingSend(id: UUID(), draftID: UUID(), accountID: UUID(), subject: "Re: Q1 roadmap review",
                                      firstRecipient: "Ana Novak", stage: .counting(until: t0.addingTimeInterval(28)))

    /// The same send, at a later stage.
    static func again(_ send: WaitingSend, _ stage: WaitingSend.Stage) -> WaitingSend {
        WaitingSend(id: send.id, draftID: send.draftID, accountID: send.accountID, subject: send.subject,
                    firstRecipient: send.firstRecipient, stage: stage, tried: send.tried)
    }

    // MARK: The quit reason

    /// Spec section 14: a logout, restart or shutdown never asks. Quit in the menu or the Dock
    /// carries no reason, and the person is asked.
    @Test func quitReasonFromItsCode() {
        for code in [kAELogOut, kAEReallyLogOut, kAEShowRestartDialog, kAERestart, kAEShowShutdownDialog, kAEShutDown] {
            #expect(QuitReason(quitReasonCode: code) == .logoutOrShutdown, "\(code)")
        }
        #expect(QuitReason(quitReasonCode: nil) == .person)
        #expect(QuitReason(quitReasonCode: kAEQuitAll) == .person)
        #expect(QuitReason(quitReasonCode: 0) == .person)
    }

    @Test func quitReasonFromATestAppleEvent() {
        func quitEvent() -> NSAppleEventDescriptor {
            .appleEvent(withEventClass: kCoreEventClass, eventID: kAEQuitApplication, targetDescriptor: nil,
                        returnID: AEReturnID(kAutoGenerateReturnID), transactionID: AETransactionID(kAnyTransactionID))
        }
        #expect(QuitReason(appleEvent: nil) == .person, "⌘Q: no Apple event")
        #expect(QuitReason(appleEvent: quitEvent()) == .person, "the Dock's Quit: no reason")

        let logout = quitEvent()
        logout.setAttribute(NSAppleEventDescriptor(typeCode: kAEReallyLogOut), forKeyword: kAEQuitReason)
        #expect(QuitReason(appleEvent: logout) == .logoutOrShutdown)

        let shutdown = quitEvent()
        shutdown.setParam(NSAppleEventDescriptor(enumCode: kAEShutDown), forKeyword: kAEQuitReason)
        #expect(QuitReason(appleEvent: shutdown) == .logoutOrShutdown, "as a parameter, as AERegistry.h has it")
    }

    // MARK: The alert

    /// SendQuit.dc.html, R21: the mock's text and three buttons, in the order added: Send Now and
    /// Quit, the default (Return); Don’t Quit, which Esc chooses; Quit.
    @Test func alertHasTheMocksButtons() {
        let alert = SendQuitAlert.alert(for: Self.question)

        #expect(alert.messageText == "1 message is still waiting to be sent")
        #expect(alert.informativeText
                    == "“Re: Q1 roadmap review” to Ana Novak sends in 0:28. If you quit now, it is sent the next time Fermata opens.")
        #expect(alert.buttons.map(\.title) == ["Send Now and Quit", "Don\u{2019}t Quit", "Quit"])
        #expect(alert.buttons.map(\.keyEquivalent) == ["\r", "\u{1b}", ""])
        #expect(SendQuitAlert.answer(for: .alertFirstButtonReturn) == .sendNowAndQuit)
        #expect(SendQuitAlert.answer(for: .alertSecondButtonReturn) == .dontQuit)
        #expect(SendQuitAlert.answer(for: .alertThirdButtonReturn) == .quit)
        #expect(SendQuitAlert.answer(for: .abort) == .dontQuit, "anything else stays")
    }

    // MARK: Each answer's reply

    @Test func dontQuitCancels() {
        let harness = Harness(answer: .dontQuit)

        #expect(harness.flow.shouldTerminate(reason: .person) == .terminateCancel)

        #expect(harness.asker.questions == [Self.question])
        #expect(harness.ledger.hurried.isEmpty && harness.check == nil && harness.replies.isEmpty)
        #expect(harness.desk.sends == [Self.counting], "still waiting")
    }

    @Test func quitQuitsAndLeavesTheSendWaiting() {
        let harness = Harness(answer: .quit)

        #expect(harness.flow.shouldTerminate(reason: .person) == .terminateNow)

        #expect(harness.asker.questions == [Self.question])
        #expect(harness.ledger.hurried.isEmpty && harness.check == nil && harness.replies.isEmpty)
    }

    /// Nothing waiting, or a logout, restart or shutdown: Fermata quits without asking.
    @Test func quitsWithoutAskingWhenNothingWaitsOrAtLogout() {
        let empty = Harness(answer: .dontQuit, sends: [])
        #expect(empty.flow.shouldTerminate(reason: .person) == .terminateNow)
        #expect(empty.asker.questions.isEmpty)

        let logout = Harness(answer: .dontQuit)
        #expect(logout.flow.shouldTerminate(reason: .logoutOrShutdown) == .terminateNow)
        #expect(logout.asker.questions.isEmpty && logout.ledger.hurried.isEmpty)
    }

    /// Send Now and Quit sends, says so in the question's place (R19), and replies once the send
    /// has gone: checked at once, then every 0.25 s.
    @Test func sendNowAndQuitRepliesOnceSent() {
        let harness = Harness(answer: .sendNowAndQuit)

        #expect(harness.flow.shouldTerminate(reason: .person) == .terminateLater)

        #expect(harness.ledger.hurried == [Self.counting.id])
        #expect(harness.asker.sending == ["Sending 1 message…"])
        guard let check = harness.check else {
            Issue.record("Send Now and Quit should start checking")
            return
        }
        harness.clock = Self.t0.addingTimeInterval(0.25)
        check()
        #expect(harness.replies.isEmpty, "still due")
        harness.desk.show([Self.again(Self.counting, .sending)])
        harness.clock = Self.t0.addingTimeInterval(0.5)
        check()
        #expect(harness.replies.isEmpty, "being sent")
        harness.desk.show([])
        check()
        #expect(harness.replies == [true], "sent")
        harness.clock = Self.t0.addingTimeInterval(0.75)
        check()
        #expect(harness.replies == [true], "one reply")
        #expect(QuitFlow.checkEvery == 0.25)
    }

    /// RF-S5: without a network the send stays due, and Fermata quits at the 10 s deadline.
    @Test func sendNowAndQuitRepliesAtTheDeadline() {
        let harness = Harness(answer: .sendNowAndQuit)
        #expect(harness.flow.shouldTerminate(reason: .person) == .terminateLater)
        guard let check = harness.check else {
            Issue.record("Send Now and Quit should start checking")
            return
        }

        harness.clock = Self.t0.addingTimeInterval(9.9)
        check()
        #expect(harness.replies.isEmpty)
        harness.clock = Self.t0.addingTimeInterval(10)
        check()
        #expect(harness.replies == [true])
    }

    /// Fixture mode: the fixture outbox lets the send go at once, so Send Now and Quit quits
    /// without waiting, and nothing is shown in the question's place.
    @Test func sendNowAndQuitWithNothingLeftQuitsAtOnce() throws {
        let model = try fixtureModel()
        #expect(model.applyLaunch(screen: "send-quit") == .quit)
        let asker = Asker(.sendNowAndQuit)
        var started = false
        let flow = QuitFlow(desk: model.sendDesk, asking: asker, now: { model.sendDesk.now() }, reply: { _ in },
                            startChecking: { _ in
                                started = true
                                return nil
                            })

        #expect(flow.shouldTerminate(reason: .person) == .terminateNow)

        #expect(asker.questions == [Self.question], "the mock's question")
        #expect(!started && asker.sending.isEmpty)
        #expect(model.sendDesk.sends.isEmpty)
    }

    /// A second Quit while Send Now and Quit waits doesn't ask again: Fermata is already quitting.
    @Test func secondQuitWhileWaitingDoesntAskAgain() {
        let harness = Harness(answer: .sendNowAndQuit)
        #expect(harness.flow.shouldTerminate(reason: .person) == .terminateLater)

        #expect(harness.flow.shouldTerminate(reason: .person) == .terminateLater)

        #expect(harness.asker.questions.count == 1)
        #expect(harness.asker.sending.count == 1)
    }

    // MARK: Sleep and wake

    /// RF-S6: a send that falls due while the Mac sleeps is overdue at the wake, and every
    /// account's runner is woken so it goes at once. The notice says so once it has gone.
    @Test func wakeSendsWhatFellDueAsleep() {
        let workspace = NotificationCenter()
        let desk = SendDesk(ledger: Ledger())
        let asleep = WaitingSend(id: UUID(), draftID: UUID(), accountID: UUID(), subject: "Re: Q1 roadmap review",
                                 firstRecipient: "Ana Novak", stage: .counting(until: Self.t0.addingTimeInterval(60)))
        desk.show([asleep])
        let wakes = Wakes()
        let watch = SleepWatch(workspaceCenter: workspace, desk: desk) { wakes.count += 1 }

        desk.now = { Self.t0 }
        workspace.post(name: NSWorkspace.willSleepNotification, object: nil)
        #expect(desk.timing.asleepSince == Self.t0)
        #expect(wakes.count == 0)

        desk.now = { Self.t0.addingTimeInterval(3600) }
        workspace.post(name: NSWorkspace.didWakeNotification, object: nil)
        #expect(wakes.count == 1)
        #expect(desk.timing.asleepSince == nil)

        desk.show([])
        #expect(desk.notice == "1 message was sent when your Mac woke.")
        withExtendedLifetime(watch) {}
    }
}
