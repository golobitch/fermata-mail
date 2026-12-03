import FermataCore
import Foundation

/// The program an email was written in, read from the marks each leaves in its HTML (dark mode,
/// DM1). Section 13 says mail people write in these three is darkened.
public nonisolated enum WritingProgram: String, Sendable, CaseIterable {
    case gmail, appleMail, outlook, other

    /// A reply quotes the mail it answers, marks and all, so the marks on the whole document
    /// count first: Apple Mail's body style, then Outlook's Word namespace. Then Gmail's
    /// `gmail_` classes, which wrap its own quote. Last, the class names a quote can carry:
    /// Apple Mail's `Apple-` and Outlook's `MsoNormal` and `WordSection1`.
    public init(sanitisedHTML html: String) {
        var reader = Reader()
        SanitisedHTML.read(html, tag: { reader.read($0) }, styleSheet: { _ in })
        self = reader.program
    }

    /// The marks gathered from one document's tags as they come.
    struct Reader {
        private var marks = Set<Mark>()

        var program: WritingProgram { Mark.allCases.first(where: marks.contains)?.program ?? .other }

        mutating func read(_ tag: SanitisedHTML.Tag) {
            if tag.name == "body", let style = tag["style"], WritingProgram.isAppleMailBody(style) { marks.insert(.appleMailBody) }
            if tag["xmlns:o"]?.lowercased().hasPrefix("urn:schemas-microsoft-com") == true { marks.insert(.wordDocument) }
            for name in tag.classes.map({ $0.lowercased() }) {
                if name.hasPrefix("gmail_") { marks.insert(.gmailClass) }
                if name.hasPrefix("apple-") { marks.insert(.appleClass) }
                if name == "msonormal" || name == "wordsection1" { marks.insert(.wordClass) }
            }
        }
    }

    /// In the order they count.
    fileprivate enum Mark: CaseIterable {
        case appleMailBody, wordDocument, gmailClass, appleClass, wordClass

        var program: WritingProgram {
            switch self {
            case .appleMailBody, .appleClass: .appleMail
            case .wordDocument, .wordClass: .outlook
            case .gmailClass: .gmail
            }
        }
    }

    /// Apple Mail writes `-webkit-nbsp-mode: space` and `line-break: after-white-space` on the body.
    fileprivate static func isAppleMailBody(_ style: String) -> Bool {
        CSS.declarations(style).contains { declaration in
            declaration.property == "-webkit-nbsp-mode"
                || (["line-break", "-webkit-line-break"].contains(declaration.property) && declaration.value.lowercased() == "after-white-space")
        }
    }

    var title: String {
        switch self {
        case .gmail: "Gmail"
        case .appleMail: "Apple Mail"
        case .outlook: "Outlook"
        case .other: "other"
        }
    }
}

/// The body report (dark mode, DM1; spec section 13, "First thing to prove"): how the stored
/// bodies would show in dark, counted by look, by the reason for own colours, by writing
/// program, and by sender. It prints counts, and sender names with counts, and nothing else: no
/// subject, no body text, no date, and no address for a sender who has a name.
public nonisolated struct BodyReport: Sendable {
    /// The three looks, in the order the report lists them.
    enum Group: CaseIterable {
        case darkened, ownColours, ownDark

        init(_ look: BodyLook) {
            switch look {
            case .darkened: self = .darkened
            case .ownColours: self = .ownColours
            case .ownDark: self = .ownDark
            }
        }

        var title: String {
            switch self {
            case .darkened: "darkened"
            case .ownColours: "own colours"
            case .ownDark: "own dark"
            }
        }
    }

    static let peopleHeading = "Written in Gmail, Apple Mail or Outlook and kept in own colours (section 13 expects none)"

    private var stored = 0
    private var html = 0
    private var notDownloaded = 0
    private var looks: [Group: Int] = [:]
    private var reasons: [OwnColoursReason: Int] = [:]
    private var programs: [WritingProgram: [Group: Int]] = [:]
    private var senders: [Group: [String: Int]] = [:]
    /// "Name (program, reason)": people's mail the rule kept in its own colours.
    private var peopleInOwnColours: [String: Int] = [:]

    /// Reads the rows once, keeping only counts.
    public init(rows: some Sequence<BodyReportRow>) {
        for row in rows { add(row) }
    }

    private mutating func add(_ row: BodyReportRow) {
        let sender = Self.sender(row.from)
        let look: BodyLook
        switch row.body {
        case .notDownloaded:
            notDownloaded += 1
            return
        case .plainText:
            look = .darkened
        case .html(let text):
            html += 1
            // One pass over the body for both: a store's bodies can run to gigabytes.
            var lookReader = BodyLookRule.Reader()
            var programReader = WritingProgram.Reader()
            SanitisedHTML.read(text) { tag in
                lookReader.read(tag)
                programReader.read(tag)
            } styleSheet: { sheet in
                lookReader.read(sheet: sheet)
            }
            look = lookReader.look
            let program = programReader.program
            programs[program, default: [:]][Group(look), default: 0] += 1
            if case .ownColours(let reason) = look, program != .other {
                peopleInOwnColours["\(sender) (\(program.title), \(reason.title))", default: 0] += 1
            }
        }
        stored += 1
        looks[Group(look), default: 0] += 1
        if case .ownColours(let reason) = look { reasons[reason, default: 0] += 1 }
        senders[Group(look), default: [:]][sender, default: 0] += 1
    }

    /// The From name, or the address when the message has none.
    private static func sender(_ from: EmailAddress) -> String {
        let name = (from.name ?? "").split(whereSeparator: \.isWhitespace).joined(separator: " ")
        if !name.isEmpty { return name }
        let address = from.address.trimmingCharacters(in: .whitespacesAndNewlines)
        return address.isEmpty ? "(no sender)" : address
    }

    /// The report as text. Each look lists its `sendersPerGroup` most frequent senders, or all
    /// of them when `nil`.
    public func text(sendersPerGroup: Int?) -> String {
        var lines = ["Fermata body report: how each stored message body would show in dark (spec section 13)", ""]
        lines += ["Bodies", Self.line(stored, "stored"), Self.line(html, "HTML"), Self.line(stored - html, "plain text only"),
                  Self.line(notDownloaded, "not downloaded yet"), ""]
        lines.append("Looks")
        for group in Group.allCases {
            lines.append(Self.line(looks[group, default: 0], group.title))
            guard group == .ownColours else { continue }
            for reason in OwnColoursReason.allCases { lines.append(Self.line(reasons[reason, default: 0], "  \(reason.title)")) }
        }
        lines += ["", "HTML bodies by writing program"]
        for program in WritingProgram.allCases {
            let counts = programs[program, default: [:]]
            let split = Group.allCases.map { "\(counts[$0, default: 0]) \($0.title)" }.joined(separator: ", ")
            lines.append(Self.line(counts.values.reduce(0, +), "\(program.title): \(split)"))
        }
        lines += ["", Self.peopleHeading] + Self.listing(peopleInOwnColours, limit: nil) + [""]
        for group in Group.allCases {
            let counts = senders[group, default: [:]]
            let shown = min(sendersPerGroup ?? counts.count, counts.count)
            let heading = "Senders, \(group.title)"
            if counts.isEmpty {
                lines.append(heading)
            } else if shown < counts.count {
                lines.append("\(heading) (\(shown) of \(counts.count), most first)")
            } else {
                lines.append("\(heading) (all \(counts.count))")
            }
            lines += Self.listing(counts, limit: shown) + [""]
        }
        return lines.joined(separator: "\n")
    }

    /// A count right-aligned in eight columns, then its label.
    private static func line(_ count: Int, _ label: String) -> String {
        let number = String(count)
        return String(repeating: " ", count: max(0, 8 - number.count)) + number + "  " + label
    }

    /// Most first, then by name; "none" when empty.
    private static func listing(_ counts: [String: Int], limit: Int?) -> [String] {
        guard !counts.isEmpty else { return [String(repeating: " ", count: 10) + "none"] }
        let sorted = counts.sorted { left, right in
            if left.value != right.value { return left.value > right.value }
            let order = left.key.localizedStandardCompare(right.key)
            return order == .orderedSame ? left.key < right.key : order == .orderedAscending
        }
        return sorted.prefix(limit ?? sorted.count).map { line($0.value, $0.key) }
    }
}

extension OwnColoursReason {
    nonisolated var title: String {
        switch self {
        case .backgroundColour: "background colour"
        case .backgroundImage: "background image"
        case .styleRule: "style rule"
        }
    }
}
