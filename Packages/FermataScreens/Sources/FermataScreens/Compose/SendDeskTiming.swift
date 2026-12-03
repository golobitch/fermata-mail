import FermataCore
import Foundation

/// Why Fermata is quitting. A logout, restart or shutdown never asks: it counts as Quit (spec
/// section 14).
public nonisolated enum QuitReason: Sendable {
    case person, logoutOrShutdown
}

/// Whether quitting goes ahead, or asks first (SendQuit.dc.html).
public nonisolated enum QuitDecision: Equatable, Sendable {
    case quit
    case ask(QuitQuestion)
}

/// The question when a message is still waiting.
public nonisolated struct QuitQuestion: Equatable, Sendable {
    /// "1 message is still waiting to be sent"
    public let title: String
    /// "“Re: Q1 roadmap review” to Ana Novak sends in 0:28. If you quit now, it is sent the next
    /// time Fermata opens."
    public let detail: String
}

/// The question's three buttons.
public nonisolated enum QuitAnswer: Sendable {
    case sendNowAndQuit, dontQuit, quit
}

/// What Fermata does after the answer.
public nonisolated enum QuitStep: Equatable, Sendable {
    case stay
    case quitNow
    /// Quit as soon as `readyToQuit(at:)` says so, and at `deadline` in any case.
    case waitThenQuit(deadline: Date)
}

/// Where Fermata was while a send fell due; the notice says which. In order: the launch, then
/// each wake.
nonisolated enum Absence: Comparable {
    /// "when Fermata reopened"
    case closed
    /// "when your Mac woke", for the wake at this time. Each wake starts a new count.
    case asleep(wokeAt: Date)
}

/// The reopen or wake notice: what it reports, and how many sends it has counted.
nonisolated struct AwayNotice: Equatable {
    let absence: Absence
    var count: Int
}

/// What the desk keeps for quitting, launch and wake.
nonisolated struct SendTiming {
    /// After Send Now and Quit: the sends waited for, and when Fermata quits anyway.
    var quitting: (sends: Set<OutboxAction.ID>, deadline: Date)?
    /// The launch, until the first list after it arrives.
    var launchedAt: Date?
    /// The last sleep, until the wake.
    var asleepSince: Date?
    /// Overdue sends that haven't ended yet, and while Fermata was closed or asleep.
    var overdue: [OutboxAction.ID: Absence] = [:]
    /// Sends a notice has counted: none is counted twice.
    var counted: Set<OutboxAction.ID> = []
}

/// What quitting, launch and wake do with waiting sends (spec section 14; owner's answers 2, 3
/// and 5). The app's alert, delegate and sleep hooks ask here; nothing here waits on a clock.
extension SendDesk {
    /// "Send Now and Quit" waits at most this long (owner's answer 2).
    public static let quitWait: TimeInterval = 10
    /// How long the line after an action stays (owner's answer 5).
    public static let lineLasts: TimeInterval = 4

    // MARK: Quitting

    /// Only a send that hasn't begun to go makes quitting ask: one counting down, or one due
    /// that is waiting for a connection (owner's answer 3). A send being sent, tried again or
    /// failed doesn't ask.
    public func quitDecision(at now: Date, reason: QuitReason) -> QuitDecision {
        let waiting = sends.filter { $0.isWaiting(at: now) }
        guard reason == .person, let first = waiting.first else { return .quit }
        let to = first.firstRecipient
        let about = to.isEmpty ? "“\(first.subject)”" : "“\(first.subject)” to \(to)"
        let when: String
        if case .counting(let until) = first.stage(at: now) {
            when = "sends in \(Self.clock(until.timeIntervalSince(now)))"
        } else {
            when = "is waiting for a connection"
        }
        guard waiting.count > 1 else {
            return .ask(QuitQuestion(title: "1 message is still waiting to be sent",
                                     detail: "\(about) \(when). If you quit now, it is sent the next time Fermata opens."))
        }
        return .ask(QuitQuestion(title: "\(waiting.count) messages are still waiting to be sent",
                                 detail: "\(about) \(when), and \(waiting.count - 1) more waiting. "
                                     + "If you quit now, they are sent the next time Fermata opens."))
    }

    /// Don't Quit stays. Quit leaves every send queued. Send Now and Quit makes every waiting
    /// send due, then waits for the sends waiting or being sent, for at most `quitWait`.
    public func answer(_ answer: QuitAnswer, at now: Date) -> QuitStep {
        switch answer {
        case .dontQuit:
            return .stay
        case .quit:
            return .quitNow
        case .sendNowAndQuit:
            let going = sends.filter { $0.isWaiting(at: now) || $0.stage(at: now) == .sending }
            let deadline = now.addingTimeInterval(Self.quitWait)
            timing.quitting = (Set(going.map(\.id)), deadline)
            sendAllNow(at: now)
            return .waitThenQuit(deadline: deadline)
        }
    }

    /// After Send Now and Quit: each send waited for has left the list (done, or taken back) or
    /// failed, or the deadline has come (RF-S5). A send put back to be tried again isn't done.
    public func readyToQuit(at now: Date) -> Bool {
        guard let quitting = timing.quitting, now < quitting.deadline else { return true }
        return quitting.sends.allSatisfy { id in
            guard let send = sends.first(where: { $0.id == id }) else { return true }
            if case .failed = send.stage { return true }
            return false
        }
    }

    // MARK: Launch and wake

    /// The first list after the launch says which sends are overdue: those whose time ended by
    /// `date`, including one the last quit interrupted, which waits to be tried again.
    public func didLaunch(at date: Date) {
        timing.launchedAt = date
    }

    public func willSleep(at date: Date) {
        timing.asleepSince = date
    }

    /// The listed sends whose time ended while the Mac was asleep are overdue.
    public func didWake(at date: Date) {
        guard let slept = timing.asleepSince else { return }
        timing.asleepSince = nil
        for send in sends {
            guard case .counting(let until) = send.stage, slept < until, until <= date else { continue }
            track(send.id, .asleep(wokeAt: date))
        }
    }

    /// "1 message was sent when Fermata reopened." or "2 messages were sent when your Mac
    /// woke." It stays until it is dismissed.
    public var notice: String? {
        guard let awayNotice else { return nil }
        let when = switch awayNotice.absence {
        case .closed: "when Fermata reopened"
        case .asleep: "when your Mac woke"
        }
        return awayNotice.count == 1 ? "1 message was sent \(when)." : "\(awayNotice.count) messages were sent \(when)."
    }

    /// The next overdue send to end done starts a new count.
    public func dismissNotice() {
        awayNotice = nil
    }

    /// The line after an action: "Sending…" until the send settles, any other line until
    /// `lineLasts` has passed since it was said.
    public func line(at now: Date) -> String? {
        if lineHeld { return line }
        guard let line, let said = lineSaid, now.timeIntervalSince(said) < Self.lineLasts else { return nil }
        return line
    }

    /// Each list: an overdue send that has left it, not taken back here, was sent; a failed one
    /// goes to the failure notice instead. The first list after a launch says which are overdue.
    func settleOverdue(_ list: [WaitingSend]) {
        if let launched = timing.launchedAt {
            timing.launchedAt = nil
            for send in list {
                switch send.stage(at: launched) {
                case .due, .sending, .stalled: track(send.id, .closed)
                case .counting, .failed: continue
                }
            }
        }
        var landed: [Absence] = []
        for (id, absence) in timing.overdue {
            if let send = list.first(where: { $0.id == id }) {
                if case .failed = send.stage { timing.overdue[id] = nil }
                continue
            }
            timing.overdue[id] = nil
            timing.counted.insert(id)
            landed.append(absence)
        }
        // In order, so that sends of two absences landing together leave the latest one's notice.
        for absence in landed.sorted() {
            if awayNotice?.absence == absence {
                awayNotice?.count += 1
            } else {
                awayNotice = AwayNotice(absence: absence, count: 1)
            }
        }
    }

    /// Overdue for this absence, unless counted already or overdue for an earlier one.
    private func track(_ id: OutboxAction.ID, _ absence: Absence) {
        guard !timing.counted.contains(id), timing.overdue[id] == nil else { return }
        timing.overdue[id] = absence
    }
}
