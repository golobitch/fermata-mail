import FermataCore
import Foundation
import Observation

/// The logic behind "Summarise" and the card (spec section 15; plan, task S6).
/// - The model runs when asked, and when a long thread opens if Settings › Summaries says so (the
///   owner, 2026-12-05). Never for a thread the reading pane doesn't show, nor on a sync.
/// - One run at a time. Leaving the thread stops it, and nothing is kept (Q6, RF-S-6).
/// - A kept summary shows by itself when you come back, unless you hid it (Q5).
/// - A summary the opening can't make is not announced; "Summarise" says why.
/// - What the model writes is kept with its thread until the thread changes, and is never
///   passed on: it goes to the card and to `thread_summary`, nowhere else.
@Observable public final class SummaryController {
    /// The run in progress.
    private struct Run {
        let id = UUID()
        let thread: MailThread.ID
        let messageCount: Int
        /// Started by opening the thread: if it can't make a summary, nothing says so.
        let isQuiet: Bool
        var task: Task<Void, Never>?
    }

    /// A thread's text, prepared once for each change in the thread (final review I4).
    private struct Prepared {
        let key: AnyHashable
        let wordCount: Int
        /// The messages a summary made now would cover: those with stored text.
        let covered: Set<Message.ID>
        /// The messages a summary reads: those with stored text and those still without.
        let reads: Set<Message.ID>
        let language: Locale.Language?
    }

    @ObservationIgnored private let model: any SummaryModel
    @ObservationIgnored private let mail: any SummaryMail
    @ObservationIgnored private let language: SummaryLanguageSetting?
    @ObservationIgnored private let now: () -> Date
    @ObservationIgnored private let timeZone: TimeZone
    @ObservationIgnored private var prepared: [MailThread.ID: Prepared] = [:]
    @ObservationIgnored private let opensSummaries: () -> Bool
    @ObservationIgnored private let settle: Duration
    /// The wait after a thread opens, then the run it starts.
    @ObservationIgnored private var opening: Task<Void, Never>?
    /// Threads an opening couldn't summarise because the model failed or doesn't handle their
    /// language, with what each held then: opening one again doesn't try again until it changes.
    /// "Summarise" still tries, and says why.
    @ObservationIgnored private var quietDeclines: [MailThread.ID: AnyHashable] = [:]
    /// The card's lines, for the device the model runs on.
    public let lines: SummaryCardModel

    /// The message the reading pane shows, as it last reported; nil when it shows none. The
    /// Message menu acts on it, so a summary is only ever made for the thread on screen.
    public private(set) var shownMessage: Message.ID?

    private var run: Run?
    /// The line for a run that couldn't make a summary, until you leave its thread.
    private var declines: [MailThread.ID: String] = [:]
    /// Bumped whenever this controller keeps, shows or hides a summary.
    private var changes = 0

    /// How long a thread stays open before it is summarised by itself, so arrowing down the list
    /// summarises only where you stop (spec section 15, "Exact values").
    public static let openingSettle: Duration = .milliseconds(500)

    /// Whether opening a long thread summarises it: Settings › Summaries, read at each opening.
    public var summarisesOnOpen: Bool { opensSummaries() }

    /// `summarisesOnOpen` is read each time a thread opens; left out, opening never summarises.
    public init(model: any SummaryModel, mail: any SummaryMail, language: SummaryLanguageSetting? = nil,
                summarisesOnOpen: @escaping () -> Bool = { false }, settle: Duration = SummaryController.openingSettle,
                device: SummaryLines.Device, now: @escaping () -> Date = Date.init, timeZone: TimeZone = .current) {
        self.model = model
        self.mail = mail
        self.language = language
        opensSummaries = summarisesOnOpen
        self.settle = settle
        lines = SummaryCardModel(device: device)
        self.now = now
        self.timeZone = timeZone
    }

    // MARK: What the pane shows

    public func state(forThreadOf message: Message.ID) -> SummaryCardState {
        _ = changes
        guard let thread = mail.thread(of: message) else { return .absent }
        if let run, run.thread == thread { return .working(messageCount: run.messageCount) }
        if let line = declines[thread] { return .cannot(line) }
        guard let prepared = prepare(thread) else { return .absent }
        if let kept = shownSummary(of: thread, prepared: prepared) {
            return kept.isHidden ? .hidden : .shown(lines.card(kept.parts, covering: kept.messageIDs.count, of: prepared.reads.count))
        }
        return prepared.wordCount > SummaryText.wordsWithoutSummary ? .ready : .absent
    }

    /// The reading pane reports the message it shows. A message of another thread, or none, stops
    /// the run and clears a line about another thread; a message of the same thread shows the
    /// same card, so the run goes on. Opening another thread summarises it once it has stayed open
    /// for `openingSettle`, if the setting says so; returns that wait and run, so a test can wait.
    @discardableResult
    public func shown(_ message: Message.ID?) -> Task<Void, Never>? {
        let before = shownMessage.flatMap { mail.thread(of: $0) }
        shownMessage = message
        let thread = message.flatMap { mail.thread(of: $0) }
        if let run, run.thread != thread {
            run.task?.cancel()
            self.run = nil
        }
        declines = declines.filter { $0.key == thread }
        guard thread != before else { return nil }
        opening?.cancel()
        opening = nil
        guard let thread, summarisesOnOpen else { return nil }
        let settle = settle
        let opening = Task { [weak self] in
            try? await Task.sleep(for: settle)
            guard !Task.isCancelled else { return }
            await self?.summariseOnOpening(thread)
        }
        self.opening = opening
        return opening
    }

    // MARK: The control

    /// Shows a kept summary again, or starts a run. Nothing while a run is working, or for a
    /// thread the pane doesn't show. Returns the run, so a test can wait for it.
    @discardableResult
    public func summarise(threadOf message: Message.ID) -> Task<Void, Never>? {
        guard run == nil, let thread = mail.thread(of: message), thread == shownMessage.flatMap({ mail.thread(of: $0) }),
            let prepared = prepare(thread)
        else { return nil }
        if let kept = shownSummary(of: thread, prepared: prepared) {
            if kept.isHidden {
                mail.setHidden(false, for: thread)
                changes += 1
            }
            return nil
        }
        guard prepared.wordCount > SummaryText.wordsWithoutSummary else { return nil }
        return start(thread, prepared: prepared, quietly: false)
    }

    public func hide(threadOf message: Message.ID) {
        guard let thread = mail.thread(of: message), let prepared = prepare(thread),
            let kept = shownSummary(of: thread, prepared: prepared), !kept.isHidden
        else { return }
        mail.setHidden(true, for: thread)
        changes += 1
    }

    /// The toolbar control and the Message menu's item for the thread of `message` (plan, call 10).
    public func control(forThreadOf message: Message.ID) -> SummaryCardModel.Control? {
        lines.control(for: state(forThreadOf: message))
    }

    /// Does what the control says: summarise the thread, returning the run if one starts, or hide its card.
    @discardableResult public func perform(_ action: SummaryCardModel.Control.Action, threadOf message: Message.ID) -> Task<Void, Never>? {
        switch action {
        case .summarise: return summarise(threadOf: message)
        case .hide:
            hide(threadOf: message)
            return nil
        }
    }

    // MARK: A run

    /// What "Summarise" would do once the thread has settled, but only where it would make a
    /// summary: not over a kept one, shown or hidden, not over a line "Summarise" gave, and not
    /// again where an opening couldn't.
    private func summariseOnOpening(_ thread: MailThread.ID) async {
        guard run == nil, thread == shownMessage.flatMap({ mail.thread(of: $0) }), declines[thread] == nil,
            let prepared = prepare(thread), prepared.wordCount > SummaryText.wordsWithoutSummary,
            shownSummary(of: thread, prepared: prepared) == nil, quietDeclines[thread] != prepared.key
        else { return }
        await start(thread, prepared: prepared, quietly: true).value
    }

    private func start(_ thread: MailThread.ID, prepared: Prepared, quietly: Bool) -> Task<Void, Never> {
        declines[thread] = nil
        var run = Run(thread: thread, messageCount: prepared.reads.count, isQuiet: quietly)
        let id = run.id
        let task: Task<Void, Never> = Task { [weak self] in await self?.summarise(thread, run: id) }
        run.task = task
        self.run = run
        return task
    }

    private func summarise(_ thread: MailThread.ID, run id: UUID) async {
        defer {
            if run?.id == id {
                run = nil
                changes += 1
            }
        }
        guard var material = mail.material(of: thread) else { return }
        let missing = material.text.missing
        if !missing.isEmpty {
            await mail.fetchTexts(of: missing)
            guard isCurrent(id) else { return }
            material = mail.material(of: thread) ?? material
        }
        let text = material.text
        // What it reads, not every message: a draft saved meanwhile doesn't stop it being kept.
        let startedFrom = Set(text.covered + text.missing)
        let summariser = Summariser(model: model, timeZone: timeZone)
        let outcome = await summariser.summarise(text, reader: material.reader, writingIn: language?.chosenLanguage).outcome
        guard isCurrent(id) else { return }
        switch outcome {
        case .summary(let parts, let covering, let writtenIn):
            let summary = ThreadSummary(
                id: UUID(), threadID: thread, messageIDs: covering, parts: parts, language: writtenIn, isHidden: false, madeAt: now())
            // A thread that gained a message meanwhile keeps nothing; "Summarise" starts again.
            _ = mail.keep(summary, startedFrom: startedFrom)
        case .declined(let decline):
            if run?.isQuiet == true {
                // The model's state is asked again at the next opening; a failure or a language
                // it doesn't handle stands until the thread changes.
                switch decline {
                case .noModel, .turnedOff, .notReady: break
                case .language, .failed: quietDeclines[thread] = mail.readingKey(of: thread)
                }
            } else {
                declines[thread] = lines.line(for: decline)
            }
        }
    }

    private func isCurrent(_ id: UUID) -> Bool {
        !Task.isCancelled && run?.id == id
    }

    // MARK: Reading the thread

    /// The kept summary, if a summary made now would cover the same messages and be written in
    /// its language. One that covered a message since moved to Trash or Junk is not shown, nor
    /// one made before a missing text arrived (final review I1), nor one in another language.
    /// "Summarise" replaces any of them (section 15).
    private func shownSummary(of thread: MailThread.ID, prepared: Prepared) -> ThreadSummary? {
        guard let kept = mail.summary(of: thread), Set(kept.messageIDs) == prepared.covered else { return nil }
        guard let expected = language?.writingLanguage ?? prepared.language else { return kept }
        return kept.language.languageCode == expected.languageCode ? kept : nil
    }

    /// Reads and prepares the thread only when it has changed since it was last prepared: the
    /// state is read whenever the pane is drawn (final review I4).
    private func prepare(_ thread: MailThread.ID) -> Prepared? {
        _ = mail.revision  // A view that reads the state follows the mail.
        guard let key = mail.readingKey(of: thread) else {
            prepared[thread] = nil
            return nil
        }
        if let cached = prepared[thread], cached.key == key { return cached }
        guard let material = mail.material(of: thread) else { return nil }
        let text = material.text
        let result = Prepared(
            key: key, wordCount: text.wordCount, covered: Set(text.covered), reads: Set(text.covered + text.missing),
            language: SummaryLanguage.main(of: text))
        prepared[thread] = result
        return result
    }
}
