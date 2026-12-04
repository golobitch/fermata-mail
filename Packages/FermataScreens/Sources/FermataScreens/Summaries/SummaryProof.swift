import FermataCore
import FermataFixtures
import Foundation

/// The proof command's text (spec section 15, "First thing to prove"; plan, call 13): a list of
/// threads to choose from, and one thread summarised with everything the model was asked and how
/// long each request took. The app prints it and quits; `scripts/summarise.sh` runs it.
public nonisolated struct SummaryProof: Sendable {
    /// What the command reads: the store (opened read-only by the caller), or the fixture threads.
    public nonisolated enum Source: Sendable {
        case store(AppDatabase)
        case fixtures(FixtureSet)
    }

    /// The words after `-summarise`.
    public nonisolated struct Options: Sendable, Equatable {
        public nonisolated enum Command: Sendable, Equatable {
            /// The most recent threads over 200 words, or every thread whose subject has the words.
            case list([String])
            /// Summarise the thread with this ID: its last eight characters, or more of it.
            case report(String)
        }

        public var command: Command
        public var fixtures: Bool
        public var showInput: Bool
        /// Lowers the tokens a request may hold; never raises them.
        public var budget: Int?
        /// The language to write the summary in, as Settings › Summaries will choose it; nil is
        /// "Same as the thread".
        public var language: Locale.Language?

        public init(command: Command, fixtures: Bool = false, showInput: Bool = false, budget: Int? = nil, language: Locale.Language? = nil) {
            self.command = command
            self.fixtures = fixtures
            self.showInput = showInput
            self.budget = budget
            self.language = language
        }

        public static let usage = """
            usage: scripts/summarise.sh list [words…] [--fixtures]
                   scripts/summarise.sh <thread ID> [--show-input] [--budget <tokens>] [--language <code>] [--fixtures]
            """

        /// `-fixtures`, the app's own option, means the same as `--fixtures`.
        public static func parse(_ arguments: [String]) -> Result<Options, UsageError> {
            var words: [String] = []
            var fixtures = false
            var showInput = false
            var budget: Int?
            var language: Locale.Language?
            var remaining = arguments[...]
            while let argument = remaining.popFirst() {
                switch argument {
                case "--fixtures", "-fixtures":
                    fixtures = true
                case "--show-input":
                    showInput = true
                case "--budget":
                    guard let value = remaining.popFirst(), let tokens = Int(value), tokens > 0 else {
                        return .failure(UsageError("--budget needs a number of tokens"))
                    }
                    budget = tokens
                case "--language":
                    guard let code = remaining.popFirst(), !code.isEmpty, !code.hasPrefix("-") else {
                        return .failure(UsageError("--language needs a language code, such as en"))
                    }
                    language = Locale.Language(identifier: code)
                default:
                    if argument.hasPrefix("-") { return .failure(UsageError("\(argument) is not an option")) }
                    words.append(argument)
                }
            }
            guard let first = words.first else { return .failure(UsageError("say list, or a thread's ID")) }
            if first == "list" {
                return .success(Options(command: .list(Array(words.dropFirst())), fixtures: fixtures, showInput: showInput, budget: budget, language: language))
            }
            guard words.count == 1 else { return .failure(UsageError("give one thread ID")) }
            return .success(Options(command: .report(first), fixtures: fixtures, showInput: showInput, budget: budget, language: language))
        }
    }

    public nonisolated struct UsageError: Error, Equatable, CustomStringConvertible {
        public let description: String

        init(_ description: String) {
            self.description = description
        }
    }

    /// The most threads `list` prints.
    static let listLimit = 30

    private let model: any SummaryModel
    private let mail: ProofMail
    private let budgetCeiling: Int?
    private let timeZone: TimeZone

    public init(model: any SummaryModel, source: Source, budgetCeiling: Int?, timeZone: TimeZone = .current) {
        self.model = model
        mail = ProofMail(source)
        self.budgetCeiling = budgetCeiling
        self.timeZone = timeZone
    }

    /// The last eight hex digits of a thread's ID: what `list` prints and `<id>` takes.
    public static func shortID(_ id: UUID) -> String {
        String(id.uuidString.lowercased().suffix(8))
    }

    // MARK: list

    public func list(matching words: [String]) async throws -> String {
        var lines = [await modelLine(), ""]
        let wanted = words.map(Self.folded)
        var rows = 0
        var anyShort = false
        for thread in try mail.threads() where rows < Self.listLimit {
            let subject = Self.folded(thread.subject)
            guard wanted.allSatisfy({ subject.contains($0) }), let material = try mail.material(of: thread.id) else { continue }
            let text = material.text
            // Without words, only threads that offer a summary; a search shows every match.
            guard text.offersSummary || !words.isEmpty else { continue }
            anyShort = anyShort || !text.offersSummary
            lines.append(await row(thread, material: material, text: text))
            rows += 1
        }
        if rows == 0 {
            lines.append(words.isEmpty ? "No thread has more than 200 words." : "No thread's subject has \(words.joined(separator: " ")).")
        }
        if anyShort {
            lines += ["", "* 200 words or fewer: the app offers no summary for these."]
        }
        return lines.joined(separator: "\n")
    }

    private func row(_ thread: MailThread, material: SummaryMaterial, text: SummaryText) async -> String {
        let language = SummaryLanguage.main(of: text)
        var tokens = "—"
        if let language, let count = try? await model.tokenCount(of: prompt(language, reader: material.reader).whole(text.entries)) {
            tokens = Self.number(count)
        }
        return [
            Self.shortID(thread.id),
            day(thread.lastMessageAt),
            Self.padded("\(material.messages.count) msg", 7),
            Self.padded("\(Self.number(text.wordCount)) words", 12) + (text.offersSummary ? " " : "*"),
            Self.padded("\(tokens) tokens", 13),
            Self.padded(language?.languageCode?.identifier ?? "?", 3, left: false),
            thread.subject,
        ].joined(separator: "  ")
    }

    // MARK: One thread

    /// `writingIn` is the language chosen for the summary; nil is "Same as the thread".
    public func report(thread input: String, showInput: Bool, writingIn chosen: Locale.Language? = nil) async throws -> String {
        let key = input.lowercased().replacingOccurrences(of: "-", with: "")
        let matches = try mail.threads().filter {
            let hex = $0.id.uuidString.lowercased().replacingOccurrences(of: "-", with: "")
            return !key.isEmpty && (hex.hasSuffix(key) || hex.hasPrefix(key))
        }
        guard matches.count < 2 else {
            return "\(matches.count) threads have an ID that matches \(input). Give more of it."
        }
        guard let thread = matches.first, let material = try mail.material(of: thread.id) else {
            return "No thread has the ID \(input)."
        }

        let text = material.text
        let language = SummaryLanguage.main(of: text)
        var lines = [await modelLine(), ""]
        lines.append("Thread \(Self.shortID(thread.id)): \(thread.subject)")
        var counts = "\(Self.counted(material.messages.count, "message")), \(text.covered.count) with stored text"
        if !text.missing.isEmpty { counts += ", \(text.missing.count) not downloaded yet" }
        lines.append("Last message \(day(thread.lastMessageAt)). \(counts). \(Self.number(text.wordCount)) words to read.")
        lines.append("Language: " + (language.map(Self.named) ?? "none found"))
        let run = await Summariser(model: model, budgetCeiling: budgetCeiling, timeZone: timeZone)
            .summarise(text, reader: material.reader, writingIn: chosen)
        if let writtenIn = run.trace.writtenIn {
            var line = "Written in: \(Self.named(writtenIn))."
            if let chosen, chosen != writtenIn {
                line += " \(Self.named(chosen)) was asked for, which the model doesn't handle."
            }
            lines.append(line)
        }
        if !text.offersSummary { lines.append("200 words or fewer: the app offers no summary for this thread.") }
        lines.append("")

        let steps = run.trace.steps
        for (index, step) in steps.enumerated() {
            var line = "Request \(index + 1) of \(steps.count), \(Self.kind(step.request.kind)): \(Self.number(step.tokens))"
            if let budget = run.trace.budget { line += " of \(Self.number(budget))" }
            line += " tokens. \(Self.seconds(step.duration)) s. " + Self.result(of: step)
            lines.append(line)
            if step.request.kind == .part, let notes = step.answer?.notes {
                lines.append("  Notes: " + notes.replacingOccurrences(of: "\n", with: "\n         "))
            }
            if showInput { lines += Self.input(of: step) }
        }
        if steps.isEmpty, showInput {
            lines += ["Nothing was sent. The text that would be sent:", "", prompt(language ?? Locale.Language(identifier: "en"), reader: material.reader).messages(text.entries), ""]
        }

        switch run.outcome {
        case .summary(let parts, let covering, _):
            lines.append("")
            lines += Self.parts(parts)
            lines += ["", "It covers \(covering.count) of the thread's \(Self.counted(material.messages.count, "message"))."]
        case .declined(let decline):
            if decline == .failed, let last = steps.last, last.answer != nil, last.request.kind != .part {
                lines.append("Nothing in the answer was left to show once it was cleaned.")
            }
            lines += ["", "Declined: " + SummaryLines.line(for: decline, on: .mac)]
        }
        return lines.joined(separator: "\n")
    }

    // MARK: Pieces

    private func modelLine() async -> String {
        let name = await model.name()
        let decline: SummaryDecline
        switch await model.availability() {
        case .available:
            guard let size = try? await model.contextSize() else { return "Model: \(name). Its request size can't be read." }
            var line = "Model: \(name), \(Self.number(size)) tokens a request"
            if budgetCeiling != nil { line += ", budget \(Self.number(Summariser.budget(contextSize: size, ceiling: budgetCeiling)))" }
            return line + "."
        case .noModel: decline = .noModel
        case .turnedOff: decline = .turnedOff
        case .notReady: decline = .notReady
        }
        return "Model: \(name), not available. " + SummaryLines.line(for: decline, on: .mac)
    }

    private func prompt(_ language: Locale.Language, reader: EmailAddress) -> SummaryPrompt {
        SummaryPrompt(reader: reader, language: language, timeZone: timeZone)
    }

    private func day(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_GB")
        formatter.timeZone = timeZone
        formatter.dateFormat = "EEE d MMM yyyy"
        return formatter.string(from: date)
    }

    /// "German (de)".
    private static func named(_ language: Locale.Language) -> String {
        "\(SummaryLanguage.englishName(of: language)) (\(language.minimalIdentifier))"
    }

    private static func parts(_ parts: SummaryParts) -> [String] {
        [("Where it stands", parts.whereItStands), ("Decided", parts.decided), ("Asked of you", parts.askedOfYou)]
            .compactMap { label, text in text.map { "\(label): \($0)" } }
    }

    private static func input(of step: SummaryTrace.Step) -> [String] {
        var lines = ["", "  ── Instructions ──", step.request.instructions, "", "  ── Prompt ──", step.request.prompt]
        if let answer = step.answer {
            lines += ["", "  ── Answer, before cleaning ──"]
            lines += parts(answer)
            if let notes = answer.notes { lines.append("Notes: \(notes)") }
        }
        return lines + [""]
    }

    private static func result(of step: SummaryTrace.Step) -> String {
        switch step.error {
        case nil: "Answered."
        case .refused(let reason): "Refused: \(reason)"
        case .unsupportedLanguage: "Refused: the model doesn't handle this language."
        case .failed(let reason): "Failed: \(reason)"
        }
    }

    private static func kind(_ kind: SummaryRequest.Kind) -> String {
        switch kind {
        case .whole: "whole"
        case .part: "part"
        case .combine: "combine"
        }
    }

    private static func seconds(_ duration: Duration) -> String {
        let (seconds, attoseconds) = duration.components
        return String(format: "%.1f", Double(seconds) + Double(attoseconds) / 1e18)
    }

    private static func counted(_ value: Int, _ noun: String) -> String {
        "\(number(value)) \(noun)\(value == 1 ? "" : "s")"
    }

    private static func number(_ value: Int) -> String {
        value.formatted(.number.locale(Locale(identifier: "en_GB")))
    }

    private static func padded(_ text: String, _ width: Int, left: Bool = true) -> String {
        let padding = String(repeating: " ", count: max(0, width - text.count))
        return left ? padding + text : text + padding
    }

    private static func folded(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
    }
}

/// The threads the proof reads, from the store or from the fixture set with the summary threads.
private nonisolated struct ProofMail: Sendable {
    private enum Kind: Sendable {
        case store(SummaryStore)
        case fixtures(threads: [MailThread], messages: [Message], bodies: [Message.ID: MessageBody], mailboxes: [Mailbox], accounts: [Account])
    }

    private let kind: Kind

    init(_ source: SummaryProof.Source) {
        switch source {
        case .store(let database):
            kind = .store(SummaryStore(database))
        case .fixtures(let fixtures):
            let bodies = Dictionary(
                (fixtures.bodies + SummaryFixtures.bodies).map { ($0.messageID, $0) }, uniquingKeysWith: { _, summary in summary })
            kind = .fixtures(
                threads: (fixtures.threads + SummaryFixtures.threads).sorted { $0.lastMessageAt > $1.lastMessageAt },
                messages: fixtures.messages + SummaryFixtures.messages, bodies: bodies,
                mailboxes: fixtures.mailboxes, accounts: fixtures.accounts)
        }
    }

    func threads() throws -> [MailThread] {
        switch kind {
        case .store(let store): try store.threads()
        case .fixtures(let threads, _, _, _, _): threads
        }
    }

    func material(of id: MailThread.ID) throws -> SummaryMaterial? {
        switch kind {
        case .store(let store):
            return try store.material(of: id)
        case .fixtures(let threads, let messages, let bodies, let mailboxes, let accounts):
            guard let thread = threads.first(where: { $0.id == id }) else { return nil }
            let own = messages.filter { $0.threadID == id }
            let account = accounts.first { $0.id == thread.accountID }
            return SummaryMaterial(
                thread: thread, messages: own,
                bodies: bodies.filter { body in own.contains { $0.id == body.key } },
                mailboxes: mailboxes.filter { $0.accountID == thread.accountID },
                reader: EmailAddress(name: account?.senderName, address: account?.address ?? ""))
        }
    }
}
