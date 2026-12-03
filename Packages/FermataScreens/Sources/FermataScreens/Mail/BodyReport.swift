import FermataCore
import Foundation

/// The program an email was written in, read from the marks each leaves in its HTML (dark mode,
/// DM1). Section 13 says mail people write in these three is darkened.
public nonisolated enum WritingProgram: String, Sendable, CaseIterable {
    case gmail, appleMail, outlook, other

    /// A reply quotes the mail it answers, marks and all, so the marks on the whole document
    /// count first: Apple Mail's body style, then Outlook's Word namespace. Then Gmail's
    /// `gmail_` classes, which wrap its own quote. Last, the marks a quote can carry: Apple Mail's
    /// `Apple-` classes, Outlook's `MsoNormal` and `WordSection1`, and Outlook on the web's
    /// `elementToProof` class and `divRplyFwdMsg` id.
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
                if name == "elementtoproof" { marks.insert(.outlookWebMark) }
            }
            if tag["id"]?.lowercased() == "divrplyfwdmsg" { marks.insert(.outlookWebMark) }
        }
    }

    /// In the order they count.
    fileprivate enum Mark: CaseIterable {
        case appleMailBody, wordDocument, gmailClass, appleClass, wordClass, outlookWebMark

        var program: WritingProgram {
            switch self {
            case .appleMailBody, .appleClass: .appleMail
            case .wordDocument, .wordClass, .outlookWebMark: .outlook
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
/// program, and by sender, and how many would change look if a near-white limit moved. The looks
/// are the rule's; the HTML bodies the rule darkens that darkening can't read as the browser does,
/// and so are shown in their own colours (DM5 fix round 2), are counted apart as well. It prints
/// counts, and sender names with counts, and nothing else: no subject, no body text, no date, and
/// no address for a sender who has a name.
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

    /// One near-white limit moved, the other left as it is (plan call 5: "The DM1 report shows how
    /// many emails sit close to that line, so the threshold can move before DM5").
    struct WhatIf: Sendable {
        let title: String
        let limits: NearWhiteLimits
    }

    static let whatIfs: [WhatIf] = [0.85, 0.95].map { WhatIf(title: "luminance limit \($0)", limits: NearWhiteLimits(luminance: $0)) }
        + [0.01, 0.04].map { WhatIf(title: "chroma limit \($0)", limits: NearWhiteLimits(chroma: $0)) }

    /// A body's look moving from one group to another under a what-if.
    struct Move: Hashable {
        let from: Group
        let to: Group
    }

    /// The moves a near-white limit can make, in the order the report lists them.
    static let moves = [Move(from: .darkened, to: .ownColours), Move(from: .ownColours, to: .darkened)]

    static let peopleHeading = "Written in Gmail, Apple Mail or Outlook and kept in own colours (section 13 expects none)"
    static let keptByTheRewriteHeading = "Darkened by the rule but kept in own colours, as darkening can't read them as the browser does"
    static let nearTheLineHeading = "Near the line: HTML bodies whose look would change if one near-white limit moved "
        + "(now luminance at least \(NearWhiteLimits.standard.luminance), chroma under \(NearWhiteLimits.standard.chroma))"

    private var stored = 0
    private var html = 0
    private var notDownloaded = 0
    private var looks: [Group: Int] = [:]
    private var reasons: [OwnColoursReason: Int] = [:]
    private var programs: [WritingProgram: [Group: Int]] = [:]
    private var senders: [Group: [String: Int]] = [:]
    /// "Name (program, reason)": people's mail the rule kept in its own colours.
    private var peopleInOwnColours: [String: Int] = [:]
    /// HTML bodies the rule darkens; of those, the ones darkening keeps in their own colours, by
    /// program, and whose they are, as "Name (program)".
    private var darkenedHTML = 0
    private var keptByTheRewrite: [WritingProgram: Int] = [:]
    private var keptByTheRewriteSenders: [String: Int] = [:]
    /// By what-if, as in `whatIfs`: the bodies that would move, and whose they are.
    private var nearTheLine: [Int: [Move: Int]] = [:]
    private var nearTheLineSenders: [Int: [String: Int]] = [:]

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
            // One pass over the body for all of it: a store's bodies can run to gigabytes.
            var lookReader = BodyLookRule.Reader(limits: [.standard] + Self.whatIfs.map(\.limits))
            var programReader = WritingProgram.Reader()
            SanitisedHTML.read(text) { tag in
                lookReader.read(tag)
                programReader.read(tag)
            } styleSheet: { sheet in
                lookReader.read(sheet: sheet)
            }
            let looks = lookReader.looks
            look = looks[0]
            for (index, whatIf) in looks.dropFirst().enumerated() where Group(whatIf) != Group(look) {
                nearTheLine[index, default: [:]][Move(from: Group(look), to: Group(whatIf)), default: 0] += 1
                nearTheLineSenders[index, default: [:]][sender, default: 0] += 1
            }
            let program = programReader.program
            programs[program, default: [:]][Group(look), default: 0] += 1
            if case .ownColours(let reason) = look, program != .other {
                peopleInOwnColours["\(sender) (\(program.title), \(reason.title))", default: 0] += 1
            }
            if case .darkened = look {
                darkenedHTML += 1
                if BodyDarkening.darkened(text) == nil {
                    keptByTheRewrite[program, default: 0] += 1
                    keptByTheRewriteSenders["\(sender) (\(program.title))", default: 0] += 1
                }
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
        lines += [Self.keptByTheRewriteHeading,
                  Self.line(keptByTheRewrite.values.reduce(0, +), "of \(darkenedHTML) HTML bodies the rule darkens")]
        lines += WritingProgram.allCases.map { Self.line(keptByTheRewrite[$0, default: 0], "  \($0.title)") } + [""]
        lines += Self.senderSection("Senders, darkened by the rule but kept in own colours", keptByTheRewriteSenders,
                                    limit: sendersPerGroup) + [""]
        for group in Group.allCases {
            lines += Self.senderSection("Senders, \(group.title)", senders[group, default: [:]], limit: sendersPerGroup) + [""]
        }
        lines.append(Self.nearTheLineHeading)
        for (index, whatIf) in Self.whatIfs.enumerated() {
            let counts = nearTheLine[index, default: [:]]
            let split = Self.moves.map { "\(counts[$0, default: 0]) \($0.from.title) → \($0.to.title)" }.joined(separator: ", ")
            lines.append(Self.line(counts.values.reduce(0, +), "\(whatIf.title): \(split)"))
        }
        lines.append("")
        for (index, whatIf) in Self.whatIfs.enumerated() {
            let counts = nearTheLineSenders[index, default: [:]]
            lines += Self.senderSection("Senders near the line, \(whatIf.title)", counts, limit: sendersPerGroup) + [""]
        }
        return lines.joined(separator: "\n")
    }

    /// A heading that says how many of the senders follow, then the `limit` most frequent, or all.
    /// A limit below zero lists none.
    private static func senderSection(_ heading: String, _ counts: [String: Int], limit: Int?) -> [String] {
        let shown = max(0, min(limit ?? counts.count, counts.count))
        if counts.isEmpty { return [heading] + listing(counts, limit: shown) }
        if shown < counts.count { return ["\(heading) (\(shown) of \(counts.count), most first)"] + listing(counts, limit: shown) }
        return ["\(heading) (all \(counts.count))"] + listing(counts, limit: shown)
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
        return sorted.prefix(max(0, limit ?? sorted.count)).map { line($0.value, $0.key) }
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
