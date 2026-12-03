import FermataCore
import Foundation
import Observation

/// One send in the Outbox: waiting out its delay, being sent, being tried again, or failed
/// (spec section 14).
public nonisolated struct WaitingSend: Identifiable, Equatable, Sendable {
    public enum Stage: Equatable, Sendable {
        /// Waiting out its delay, until this time.
        case counting(until: Date)
        /// Its time is up, and it hasn't begun to go: no connection yet, or the delay is Off.
        case due
        /// The runner has it.
        case sending
        /// Tried, and waiting to be tried again. Edit only: an earlier try may have reached the
        /// server (owner's answer 4).
        case stalled
        /// Failed for good; the notice at the foot of the message list reports it.
        case failed(reason: String)
    }

    public let id: OutboxAction.ID
    public let draftID: Draft.ID
    public let accountID: Account.ID
    /// "(No subject)" when the draft has none.
    public let subject: String
    /// The first recipient's name, or address.
    public let firstRecipient: String
    /// The stage when the list was made; `stage(at:)` for a later time.
    public let stage: Stage
    /// Tried at least once before: an earlier try may have reached the server, so it has no
    /// Undo, and Edit takes back only the retry (owner's answer 4). A stalled send always has.
    public let tried: Bool

    public init(id: OutboxAction.ID, draftID: Draft.ID, accountID: Account.ID, subject: String, firstRecipient: String,
                stage: Stage, tried: Bool = false) {
        self.id = id
        self.draftID = draftID
        self.accountID = accountID
        self.subject = subject
        self.firstRecipient = firstRecipient
        self.stage = stage
        self.tried = tried || stage == .stalled
    }

    /// The stage at `now`: a count that has run out is due.
    public func stage(at now: Date) -> Stage {
        if case .counting(let until) = stage, until <= now { return .due }
        return stage
    }

    /// Not begun to go at `now`, so Undo and Edit can still win and Send now can hurry it.
    func isWaiting(at now: Date) -> Bool {
        switch stage(at: now) {
        case .counting, .due: true
        case .sending, .stalled, .failed: false
        }
    }

    /// An outbox send, at `now`; `nil` for any other action, and for a send that is done.
    init?(_ action: OutboxAction, subject: String, recipients: [EmailAddress], at now: Date) {
        guard case .send(let draftID) = action.kind else { return nil }
        let stage: Stage
        switch action.state {
        case .done: return nil
        case .running: stage = .sending
        case .failed(let reason): stage = .failed(reason: reason)
        case .queued where action.attempts > 0: stage = .stalled
        case .queued:
            if let time = action.notBefore, time > now { stage = .counting(until: time) } else { stage = .due }
        }
        let first = recipients.first.map { recipient in recipient.name.flatMap { $0.isEmpty ? nil : $0 } ?? recipient.address }
        self.init(id: action.id, draftID: draftID, accountID: action.accountID, subject: subject.isEmpty ? "(No subject)" : subject,
                  firstRecipient: first ?? "", stage: stage, tried: action.attempts > 0)
    }

    /// Store mode: the snapshot's waiting sends, then its failed ones, whose drafts `draft` reads.
    public static func list(_ snapshot: MailSnapshot, at now: Date, draft: (Draft.ID) -> Draft?) -> [WaitingSend] {
        let waiting = snapshot.waitingSends.compactMap { WaitingSend($0.action, draft: $0.draft, at: now) }
        let failed = snapshot.failedActions.compactMap { action -> WaitingSend? in
            guard case .send(let draftID) = action.kind else { return nil }
            return WaitingSend(action, draft: draft(draftID), at: now)
        }
        return waiting + failed
    }

    private init?(_ action: OutboxAction, draft: Draft?, at now: Date) {
        self.init(action, subject: draft?.subject ?? "", recipients: (draft.map { $0.to + $0.cc + $0.bcc }) ?? [], at: now)
    }
}

/// What Undo, Edit or Send now did.
public nonisolated enum SendOutcome: Equatable, Sendable {
    /// Undo won: the draft is back in Drafts, and nothing was sent.
    case backInDrafts
    /// Edit won: open this draft.
    case editing(Draft.ID)
    /// Send now: it is due now.
    case sending
    /// Undo or Edit lost: the send has begun to go.
    case alreadySent(subject: String)
    /// No such send waiting, or not one this action applies to.
    case nothingWaiting
}

/// The banner at the foot of the main window (MainSending.dc.html).
public nonisolated struct SendBannerContent: Equatable, Sendable {
    public let sendID: OutboxAction.ID
    /// "0:28"
    public let clock: String
    /// "Re: Q1 roadmap review, to Ana Novak"
    public let about: String
    /// "2 more waiting"; `nil` when no other send waits.
    public let moreWaiting: String?
}

/// What the foot of the main window shows (MainSending.dc.html), from the bottom up: the banner,
/// the line after an action and the reopen or wake notice. Each shows when it has something to say.
public nonisolated struct SendFoot: Equatable, Sendable {
    public let banner: SendBannerContent?
    public let line: String?
    public let notice: String?
}

/// Where the desk's decisions are made: the store, through `SyncController`, or the fixture
/// outbox (plan call 15). Each answer is decided in one step, so a decision and the runner's
/// claim can't both win.
public protocol SendLedger: AnyObject {
    /// Undo and Edit: takes the send back if it hasn't begun to go.
    func withdraw(_ id: OutboxAction.ID) -> SendWithdrawal
    /// Send now: a send that hasn't begun to go becomes due at `now`. `false` once begun, or gone.
    func sendNow(_ id: OutboxAction.ID, at now: Date) -> Bool
    /// Edit on a send that has been tried: takes the retry back unless the runner has it
    /// (owner's answer 4).
    func withdrawRetry(_ id: OutboxAction.ID) -> SendWithdrawal
    /// Saves the draft to the server's Drafts, as closing Compose does (plan call 3).
    func saveToDrafts(_ draft: Draft.ID)
}

/// Every send the window knows of, and the one place Undo, Edit and Send now go through (spec
/// section 14). The banner, the Outbox and the quit question read `sends`. `now` is passed in:
/// the fixture instant in fixture mode, the real time in store mode. Only the line's time stamp,
/// and a list's check of a hurried send's deadline, read the `now` clock, because Undo, Edit and
/// a new list take no time.
@Observable public final class SendDesk {
    /// What the banner, the Outbox and the quit question read: waiting and being sent, in the
    /// order they fall due, then tried again or failed.
    public private(set) var sends: [WaitingSend] = []
    /// The line after an action (plan call 8): "Back in Drafts. Nothing was sent.", "Sending…",
    /// "Sent to Ana Novak." or "“Re: Q1 roadmap review” was already sent." The view reads
    /// `line(at:)`: "Sending…" until the send settles, any other line for 4 seconds (owner's
    /// answer 5).
    public var line: String? {
        didSet {
            lineSaid = now()
            lineIsSending = false
        }
    }
    /// What the reopen and wake notice has counted; `notice` is its text (SendDeskTiming).
    var awayNotice = AwayNotice()

    @ObservationIgnored public var ledger: (any SendLedger)?
    /// The time `line` is stamped with, since Undo and Edit take no `now`, and the time a list
    /// checks hurried sends' deadlines against (R22). Send now must be given the same clock's
    /// time. Tests set it.
    @ObservationIgnored public var now: () -> Date = Date.init
    /// When `line` was last set.
    @ObservationIgnored var lineSaid: Date?
    /// The line is Send now's "Sending…".
    @ObservationIgnored private(set) var lineIsSending = false
    /// Quitting, launch and wake (SendDeskTiming).
    @ObservationIgnored var timing = SendTiming()
    /// Sends hurried with Send now, until they settle: done, failed, tried and put back, taken
    /// back, or not taken by the runner in time (R22).
    @ObservationIgnored private var hurried: [OutboxAction.ID: Hurried] = [:]
    /// Sends this desk withdrew, until a list arrives without them: a list made before the
    /// withdrawal must not bring them back.
    @ObservationIgnored private var withdrawn: Set<OutboxAction.ID> = []

    public init(ledger: (any SendLedger)? = nil) {
        self.ledger = ledger
    }

    /// Replaces the list: each store snapshot, or the fixture outbox after it changes. A hurried
    /// send that has left the list, neither withdrawn here nor failed, was sent; so was an
    /// overdue send the notice waits for. A hurried send that failed, or was tried and put back,
    /// settles with no line: the Outbox and the failure notice report it (R22).
    public func show(_ list: [WaitingSend]) {
        withdrawn.formIntersection(list.map(\.id))
        let shown = list.filter { !withdrawn.contains($0.id) }
        let now = now()
        for (id, var send) in hurried {
            // R22: not taken by its deadline, so "Sending…" ended then, with no line. A later
            // claim or send of it isn't Send now's to report.
            guard send.began || now < send.deadline else {
                hurried[id] = nil
                continue
            }
            guard let listed = shown.first(where: { $0.id == id }) else {
                hurried[id] = nil
                line = send.to.isEmpty ? "Sent." : "Sent to \(send.to)."
                continue
            }
            switch listed.stage {
            case .failed, .stalled:
                hurried[id] = nil
            case .sending:
                send.began = true
                hurried[id] = send
            case .counting, .due:
                continue
            }
        }
        settleOverdue(shown)
        sends = shown
    }

    // MARK: The banner

    /// The counting send that goes first, unless the Outbox is open: it shows the same controls.
    /// It goes at 0:00.
    public func banner(at now: Date, outboxOpen: Bool) -> SendBannerContent? {
        guard !outboxOpen else { return nil }
        let counting = sends.compactMap { send -> (send: WaitingSend, until: Date)? in
            guard case .counting(let until) = send.stage(at: now) else { return nil }
            return (send, until)
        }
        // `min` keeps the first of equals: the list is in queue order.
        guard let first = counting.min(by: { $0.until < $1.until }) else { return nil }
        let others = sends.filter { $0.id != first.send.id && $0.isWaiting(at: now) }.count
        let to = first.send.firstRecipient
        return SendBannerContent(sendID: first.send.id, clock: Self.clock(first.until.timeIntervalSince(now)),
                                 about: to.isEmpty ? first.send.subject : "\(first.send.subject), to \(to)",
                                 moreWaiting: others > 0 ? "\(others) more waiting" : nil)
    }

    /// The foot of the main window at `now`. The line shows with the banner, so "was already
    /// sent" or "Sending…" doesn't wait for another send's clock to run out.
    public func foot(at now: Date, outboxOpen: Bool) -> SendFoot {
        SendFoot(banner: banner(at: now, outboxOpen: outboxOpen), line: line(at: now), notice: notice)
    }

    /// m:ss, rounded up to the whole second, never below 0:00 (plan call 6).
    public static func clock(_ remaining: TimeInterval) -> String {
        let seconds = max(0, Int(remaining.rounded(.up)))
        let rest = seconds % 60
        return "\(seconds / 60):\(rest < 10 ? "0" : "")\(rest)"
    }

    /// The send that would still read this draft, so opening the draft must go through Edit
    /// first (R23): any of its sends but a failed one, which reads it no more.
    public func send(forDraft draftID: Draft.ID) -> WaitingSend? {
        sends.first { send in
            guard send.draftID == draftID else { return false }
            if case .failed = send.stage { return false }
            return true
        }
    }

    /// Undo Send (plan call 9). With the Outbox open, its selected send if Undo applies to it,
    /// else nothing; with it closed, the banner's send. It never cancels a send that isn't on screen.
    public func undoSendTarget(outboxOpen: Bool, selectedInOutbox: OutboxAction.ID?, at now: Date) -> OutboxAction.ID? {
        guard outboxOpen else { return banner(at: now, outboxOpen: false)?.sendID }
        guard let selected = selectedInOutbox, send(selected)?.isWaiting(at: now) == true else { return nil }
        return selected
    }

    // MARK: Undo, Edit and Send now

    /// The send goes back to Drafts if it hasn't begun to go. A send that has been tried has no
    /// Undo: an earlier try may have reached the server (owner's answer 4).
    ///
    /// When the ledger can't decide (no such send, or the database refused), the send stays
    /// listed and nothing is said: the next snapshot shows what happened.
    @discardableResult
    public func undo(_ id: OutboxAction.ID) -> SendOutcome {
        guard let send = send(id), !send.tried, let ledger else { return .nothingWaiting }
        if case .failed = send.stage { return .nothingWaiting }
        // Forgotten first: the fixture outbox lists its change before the ledger returns.
        let hurriedTo = hurried.removeValue(forKey: id)
        switch ledger.withdraw(id) {
        case .withdrawn(let draftID):
            withdrew(id)
            ledger.saveToDrafts(draftID)
            line = "Back in Drafts. Nothing was sent."
            return .backInDrafts
        case .started:
            line = "“\(send.subject)” was already sent."
            return .alreadySent(subject: send.subject)
        case .missing:
            hurried[id] = hurriedTo
            return .nothingWaiting
        }
    }

    /// The send is taken back and its draft is to be opened. A send that has been tried is
    /// taken back unless the runner is sending it at that moment (owner's answer 4). As with
    /// Undo, a ledger that can't decide leaves the send listed. A failed send can't go, so its
    /// draft opens with nothing taken back, and its row stays for Dismiss: the failure notice's
    /// Open Draft.
    public func edit(_ id: OutboxAction.ID) -> SendOutcome {
        guard let send = send(id), let ledger else { return .nothingWaiting }
        if case .failed = send.stage { return .editing(send.draftID) }
        let hurriedTo = hurried.removeValue(forKey: id)
        switch send.tried ? ledger.withdrawRetry(id) : ledger.withdraw(id) {
        case .withdrawn(let draftID):
            withdrew(id)
            return .editing(draftID)
        case .started:
            line = send.tried ? "“\(send.subject)” is being sent." : "“\(send.subject)” was already sent."
            return .alreadySent(subject: send.subject)
        case .missing:
            hurried[id] = hurriedTo
            return .nothingWaiting
        }
    }

    /// The send's delay ends now. It queues nothing, so pressing it twice can't send twice.
    @discardableResult
    public func sendNow(_ id: OutboxAction.ID, at now: Date) -> SendOutcome {
        guard let send = send(id), send.isWaiting(at: now), let ledger else { return .nothingWaiting }
        // Noted first: the fixture outbox lists its change before the ledger returns.
        hurried[id] = Hurried(to: send.firstRecipient, pressed: now)
        guard ledger.sendNow(id, at: now) else {
            hurried[id] = nil
            return .nothingWaiting
        }
        if let index = sends.firstIndex(where: { $0.id == id }) {
            sends[index] = WaitingSend(id: send.id, draftID: send.draftID, accountID: send.accountID, subject: send.subject,
                                       firstRecipient: send.firstRecipient, stage: .due, tried: send.tried)
            line = "Sending…"
            lineIsSending = true
        }
        return .sending
    }

    /// A send hurried with Send now hasn't settled at `now` (plan call 8): it isn't done, failed,
    /// tried and put back or taken back, and the runner took it, or `quitWait` since Send now
    /// hasn't passed (R22).
    func isHurrying(at now: Date) -> Bool {
        hurried.values.contains { $0.began || now < $0.deadline }
    }

    /// When "Sending…" ends by the clock alone, after `now`: the deadline of each hurried send
    /// the runner hasn't taken yet (R22).
    func hurryDeadlines(after now: Date) -> [Date] {
        hurried.values.filter { !$0.began && $0.deadline > now }.map(\.deadline)
    }

    /// Every send that hasn't begun to go becomes due: Send Now and Quit, and the iPhone's rule
    /// for an app that is left (spec section 14).
    public func sendAllNow(at now: Date) {
        guard let ledger else { return }
        for send in sends where send.isWaiting(at: now) {
            _ = ledger.sendNow(send.id, at: now)
        }
    }

    private func send(_ id: OutboxAction.ID) -> WaitingSend? {
        sends.first { $0.id == id }
    }

    /// A send hurried with Send now.
    private struct Hurried {
        /// Who it goes to, for "Sent to …".
        let to: String
        /// When Send now was pressed.
        let pressed: Date
        /// Listed as being sent before `deadline`: "Sending…" then waits on the send, however
        /// slow the server.
        var began = false

        /// Not taken by the runner by then (its account waits for sign-in, say), it ends
        /// "Sending…" with no line (R22). The Outbox still lists it.
        var deadline: Date { pressed.addingTimeInterval(SendDesk.quitWait) }
    }

    /// Taken back here: off the list, and kept off it until a list arrives without it. A notice
    /// never counts it: nothing was sent.
    private func withdrew(_ id: OutboxAction.ID) {
        sends.removeAll { $0.id == id }
        withdrawn.insert(id)
        timing.overdue[id] = nil
    }
}
