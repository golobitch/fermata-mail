import FermataCore
import Foundation
import Observation

/// The logic behind "Summarise" and the card (spec section 15; plan, task S6).
/// - The model runs only when asked: never on opening, selecting, a sync or a launch.
/// - One run at a time. Leaving the thread stops it, and nothing is kept (Q6, RF-S-6).
/// - A kept summary shows by itself when you come back, unless you hid it (Q5).
/// - What the model writes is kept with its thread until the thread changes, and is never
///   passed on: it goes to the card and to `thread_summary`, nowhere else.
@Observable public final class SummaryController {
    /// The run in progress.
    private struct Run {
        let id = UUID()
        let thread: MailThread.ID
        let messageCount: Int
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

    public init(model: any SummaryModel, mail: any SummaryMail, language: SummaryLanguageSetting? = nil, device: SummaryLines.Device,
                now: @escaping () -> Date = Date.init, timeZone: TimeZone = .current) {
        self.model = model
        self.mail = mail
        self.language = language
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
    /// same card, so the run goes on.
    public func shown(_ message: Message.ID?) {
        shownMessage = message
        let thread = message.flatMap { mail.thread(of: $0) }
        if let run, run.thread != thread {
            run.task?.cancel()
            self.run = nil
        }
        declines = declines.filter { $0.key == thread }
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
        declines[thread] = nil
        var run = Run(thread: thread, messageCount: prepared.reads.count)
        let id = run.id
        run.task = Task { [weak self] in await self?.summarise(thread, run: id) }
        self.run = run
        return run.task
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
            declines[thread] = lines.line(for: decline)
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
