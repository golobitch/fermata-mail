import FermataCore
import Foundation

/// Where the summary controller reads a thread and keeps what it writes: the store, or with
/// `-fixtures`, which opens no database, the app model's fixture mail.
public protocol SummaryMail: AnyObject {
    /// Changes whenever the mail does; reading it lets a view follow the mail.
    var revision: Int { get }
    func thread(of message: Message.ID) -> MailThread.ID?
    /// Changes whenever what a summary of the thread reads does, and is cheap to read: the thread
    /// is read in full only when it changes (final review I4). `nil` when there's no such thread.
    func readingKey(of thread: MailThread.ID) -> AnyHashable?
    func material(of thread: MailThread.ID) -> SummaryMaterial?
    func summary(of thread: MailThread.ID) -> ThreadSummary?
    /// Keeps it only if the messages a summary reads are still `startedFrom` (RF-S-3).
    func keep(_ summary: ThreadSummary, startedFrom: Set<Message.ID>) -> Bool
    func setHidden(_ hidden: Bool, for thread: MailThread.ID)
    /// Asks for the texts that aren't stored yet and waits for them, for as long as it waits
    /// (plan, Q3). What doesn't arrive, offline for example, is left out.
    func fetchTexts(of messages: [Message.ID]) async
}

/// The store: kept summaries in `thread_summary`, missing texts asked for through the loader the
/// reading pane uses when you open a message. That is ordinary incoming sync; no mail goes out.
public final class StoreSummaryMail: SummaryMail {
    /// How long "Summarise" waits for texts that aren't stored yet: Fermata's own number.
    public static let textWait: Duration = .seconds(10)

    private let store: SummaryStore
    private let requestBody: (Message.ID) -> Void
    private let textWait: Duration
    private let mailRevision: () -> Int

    public init(_ store: SummaryStore, requestBody: @escaping (Message.ID) -> Void = { _ in }, bodyWait: Duration = StoreSummaryMail.textWait,
                revision: @escaping () -> Int = { 0 }) {
        self.store = store
        self.requestBody = requestBody
        textWait = bodyWait
        mailRevision = revision
    }

    public var revision: Int { mailRevision() }

    public func thread(of message: Message.ID) -> MailThread.ID? {
        try? store.thread(ofMessage: message)
    }

    public func readingKey(of thread: MailThread.ID) -> AnyHashable? {
        guard let key = try? store.readingKey(of: thread) else { return nil }
        return AnyHashable(key)
    }

    public func material(of thread: MailThread.ID) -> SummaryMaterial? {
        try? store.material(of: thread)
    }

    public func summary(of thread: MailThread.ID) -> ThreadSummary? {
        try? store.summary(of: thread)
    }

    public func keep(_ summary: ThreadSummary, startedFrom: Set<Message.ID>) -> Bool {
        (try? store.keep(summary, startedFrom: startedFrom)) ?? false
    }

    public func setHidden(_ hidden: Bool, for thread: MailThread.ID) {
        try? store.setHidden(hidden, for: thread)
    }

    public func fetchTexts(of messages: [Message.ID]) async {
        guard let first = messages.first, let thread = thread(of: first) else { return }
        for message in messages { requestBody(message) }
        let deadline = ContinuousClock.now + textWait
        while ContinuousClock.now < deadline, !Task.isCancelled {
            let stored = Set(material(of: thread)?.bodies.keys.map { $0 } ?? [])
            if messages.allSatisfy(stored.contains) { return }
            try? await Task.sleep(for: .milliseconds(100))
        }
    }
}

/// `-fixtures`: the app model's mail, with summaries kept in memory for the run.
public final class FixtureSummaryMail: SummaryMail {
    private weak var model: AppModel?
    private var kept: [MailThread.ID: ThreadSummary] = [:]

    public init(_ model: AppModel) {
        self.model = model
    }

    public var revision: Int { model?.listRevision ?? 0 }

    public func thread(of message: Message.ID) -> MailThread.ID? {
        model?.messages.first { $0.id == message }?.threadID
    }

    /// The fixture mail changes only through the app model, whose list revision follows it.
    public func readingKey(of thread: MailThread.ID) -> AnyHashable? {
        guard let model, model.threads.contains(where: { $0.id == thread }) else { return nil }
        return AnyHashable(model.listRevision)
    }

    public func material(of thread: MailThread.ID) -> SummaryMaterial? {
        guard let model, let mailThread = model.threads.first(where: { $0.id == thread }) else { return nil }
        let messages = model.messages.filter { $0.threadID == thread }
        var bodies: [Message.ID: MessageBody] = [:]
        for message in messages {
            if let body = model.body(of: message.id) { bodies[message.id] = body }
        }
        let account = model.account(mailThread.accountID)
        return SummaryMaterial(
            thread: mailThread, messages: messages, bodies: bodies,
            mailboxes: model.mailboxes.filter { $0.accountID == mailThread.accountID },
            reader: EmailAddress(name: account?.senderName, address: account?.address ?? ""))
    }

    public func summary(of thread: MailThread.ID) -> ThreadSummary? {
        kept[thread]
    }

    public func keep(_ summary: ThreadSummary, startedFrom: Set<Message.ID>) -> Bool {
        guard let model,
            SummaryText.reads(model.messages.filter { $0.threadID == summary.threadID }, mailboxes: model.mailboxes) == startedFrom
        else { return false }
        kept[summary.threadID] = summary
        return true
    }

    public func setHidden(_ hidden: Bool, for thread: MailThread.ID) {
        kept[thread]?.isHidden = hidden
    }

    /// The fixtures hold what they hold.
    public func fetchTexts(of messages: [Message.ID]) async {}
}
