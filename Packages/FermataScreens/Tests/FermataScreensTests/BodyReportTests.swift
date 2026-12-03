import FermataCore
import FermataSync
import Foundation
import Testing
@testable import FermataScreens

/// Dark mode, DM1: the report the owner reads on their own mail before any body work starts
/// (spec section 13, "First thing to prove"). Counts, and sender names with counts; nothing else.
struct BodyReportTests {
    static let ana = EmailAddress(name: "Ana Novak", address: "ana@example.test")
    static let bor = EmailAddress(name: "Bor Kralj", address: "bor@example.test")

    static func row(_ fixture: String, from name: String) throws -> BodyReportRow {
        BodyReportRow(from: EmailAddress(name: name, address: "\(name.prefix(3).lowercased())@example.test"),
                      body: .html(try BodyFixtures.stored(fixture)))
    }

    static func plain(from address: EmailAddress) -> BodyReportRow {
        BodyReportRow(from: address, body: .plainText)
    }

    /// A body that is one table painted `hex`.
    static func painted(_ hex: String, from address: EmailAddress) -> BodyReportRow {
        BodyReportRow(from: address, body: .html(HTMLSanitizer.sanitize("<table bgcolor=\"\(hex)\"><tr><td>Notes</td></tr></table>")))
    }

    @Test func countsByLookReasonAndProgram() throws {
        let rows = [
            try Self.row("gmail-reply", from: "Bor Kralj"),
            try Self.row("apple-mail", from: "Hana Kos"),
            try Self.row("outlook-desktop", from: "Marko Horvat"),
            try Self.row("outlook-web", from: "Tina Zajc"),
            try Self.row("highlight", from: "Bor Kralj"),
            try Self.row("newsletter-table-bgcolor", from: "Garden Notes"),
            try Self.row("receipt-background-image", from: "Oak & Fern Bakery"),
            try Self.row("style-block-hero", from: "Seed Shop"),
            try Self.row("meta-color-scheme", from: "Parcel Desk"),
            try Self.row("media-prefers-dark", from: "Choir"),
            Self.plain(from: Self.ana),
            BodyReportRow(from: EmailAddress(name: "Luka Zupan", address: "luka@example.test"), body: .notDownloaded),
        ]

        let text = BodyReport(rows: rows).text(sendersPerGroup: nil)

        #expect(Self.section("Bodies", in: text) == [
            "      11  stored",
            "      10  HTML",
            "       1  plain text only",
            "       1  not downloaded yet",
        ])
        #expect(Self.section("Looks", in: text) == [
            "       6  darkened",
            "       3  own colours",
            "       1    background colour",
            "       1    background image",
            "       1    style rule",
            "       2  own dark",
        ])
        #expect(Self.section("HTML bodies by writing program", in: text) == [
            "       1  Gmail: 1 darkened, 0 own colours, 0 own dark",
            "       1  Apple Mail: 1 darkened, 0 own colours, 0 own dark",
            "       2  Outlook: 2 darkened, 0 own colours, 0 own dark",
            "       6  other: 1 darkened, 3 own colours, 2 own dark",
        ])
        #expect(Self.section(BodyReport.peopleHeading, in: text) == ["          none"])
    }

    @Test func sendersSortedByCountThenName() {
        let orders = EmailAddress(name: nil, address: "orders@example.test")
        let cene = EmailAddress(name: "Cene Bizjak", address: "cene@example.test")
        let rows = [Self.bor, Self.ana, orders, cene, Self.bor, cene, Self.ana, cene].map(Self.plain)
        let report = BodyReport(rows: rows)

        #expect(Self.section("Senders, darkened (3 of 4, most first)", in: report.text(sendersPerGroup: 3)) == [
            "       3  Cene Bizjak",
            "       2  Ana Novak",
            "       2  Bor Kralj",
        ])
        #expect(Self.section("Senders, darkened (all 4)", in: report.text(sendersPerGroup: nil)) == [
            "       3  Cene Bizjak",
            "       2  Ana Novak",
            "       2  Bor Kralj",
            "       1  orders@example.test",
        ])
        #expect(Self.section("Senders, own colours", in: report.text(sendersPerGroup: nil)) == ["          none"])
    }

    @Test func negativeSenderLimitListsNone() {
        #expect(BodyReport(rows: [Self.plain(from: Self.ana)]).text(sendersPerGroup: -1).contains("Senders, darkened (0 of 1, most first)"))
    }

    /// Section 13 says mail people write in Gmail, Apple Mail or Outlook is darkened. Any that
    /// isn't is listed on its own, with the program and the reason, so the rule can be fixed.
    @Test func peopleMailKeptInOwnColoursIsListed() throws {
        let banner = ##"<div class=WordSection1><table bgcolor="#DDEEFF"><tr><td>Office closed on Friday</td></tr></table>"##
        let outlook = HTMLSanitizer.sanitize(try BodyFixtures.raw("outlook-desktop").replacing("<div class=WordSection1>", with: banner))
        let rows = [
            BodyReportRow(from: EmailAddress(name: "Mia Kovač", address: "mia@example.test"), body: .html(outlook)),
            BodyReportRow(from: EmailAddress(name: "Mia Kovač", address: "mia@example.test"), body: .html(outlook)),
            try Self.row("newsletter-table-bgcolor", from: "Garden Notes"),
            try Self.row("gmail-reply", from: "Bor Kralj"),
        ]

        let text = BodyReport(rows: rows).text(sendersPerGroup: nil)

        #expect(Self.section(BodyReport.peopleHeading, in: text) == ["       2  Mia Kovač (Outlook, background colour)"])
        #expect(Self.section("Senders, own colours (all 2)", in: text) == ["       2  Mia Kovač", "       1  Garden Notes"])
    }

    /// Final review, I3: a body the rule darkens that darkening can't read as the browser does is
    /// shown in its own colours (DM5 fix round 2). Those are counted on their own, by writing
    /// program and by sender with the program, and every other group and number is as before.
    @Test func bodiesTheRewriteKeepsInOwnColoursAreCountedApart() throws {
        let mia = EmailAddress(name: "Mia Kovač", address: "mia@example.test")
        let rows = [
            BodyReportRow(from: mia, body: .html(Self.outlookWithAVariable)),
            BodyReportRow(from: mia, body: .html(Self.outlookWithAVariable)),
            BodyReportRow(from: Self.bor, body: .html(Self.gmailWithAShadow)),
            BodyReportRow(from: EmailAddress(name: "Rowing Club", address: "club@example.test"), body: .html(Self.blockInAHighlight)),
            try Self.row("gmail-reply", from: "Ana Novak"),
            try Self.row("newsletter-table-bgcolor", from: "Garden Notes"),
            Self.plain(from: Self.ana),
        ]
        for html in [Self.outlookWithAVariable, Self.gmailWithAShadow, Self.blockInAHighlight] {
            #expect(BodyLookRule.look(ofSanitisedHTML: html) == .darkened, "\(html)")
            #expect(BodyDarkening.darkened(html) == nil, "\(html)")
        }

        let report = BodyReport(rows: rows)
        let text = report.text(sendersPerGroup: nil)

        #expect(Self.section(BodyReport.keptByTheRewriteHeading, in: text) == [
            "       4  of 5 HTML bodies the rule darkens",
            "       1    Gmail",
            "       0    Apple Mail",
            "       2    Outlook",
            "       1    other",
        ])
        #expect(Self.section("Senders, darkened by the rule but kept in own colours (all 3)", in: text) == [
            "       2  Mia Kovač (Outlook)",
            "       1  Bor Kralj (Gmail)",
            "       1  Rowing Club (other)",
        ])
        #expect(Self.section("Senders, darkened by the rule but kept in own colours (1 of 3, most first)",
                             in: report.text(sendersPerGroup: 1)) == ["       2  Mia Kovač (Outlook)"])
        #expect(Self.section("Looks", in: text) == [
            "       6  darkened",
            "       1  own colours",
            "       1    background colour",
            "       0    background image",
            "       0    style rule",
            "       0  own dark",
        ], "counted by the rule, as before")
        #expect(Self.section("HTML bodies by writing program", in: text) == [
            "       2  Gmail: 2 darkened, 0 own colours, 0 own dark",
            "       0  Apple Mail: 0 darkened, 0 own colours, 0 own dark",
            "       2  Outlook: 2 darkened, 0 own colours, 0 own dark",
            "       2  other: 1 darkened, 1 own colours, 0 own dark",
        ])
        #expect(Self.section(BodyReport.peopleHeading, in: text) == ["          none"])
        #expect(Self.section("Senders, darkened (all 4)", in: text) == [
            "       2  Ana Novak",
            "       2  Mia Kovač",
            "       1  Bor Kralj",
            "       1  Rowing Club",
        ])
    }

    @Test func noBodyKeptByTheRewriteListsNone() throws {
        let text = BodyReport(rows: [try Self.row("gmail-reply", from: "Bor Kralj"), Self.plain(from: Self.ana)]).text(sendersPerGroup: nil)
        #expect(Self.section(BodyReport.keptByTheRewriteHeading, in: text) == [
            "       0  of 1 HTML bodies the rule darkens",
            "       0    Gmail",
            "       0    Apple Mail",
            "       0    Outlook",
            "       0    other",
        ])
        #expect(Self.section("Senders, darkened by the rule but kept in own colours", in: text) == ["          none"])
    }

    /// Invented bodies the rule darkens and darkening can't read: Outlook's text in a colour from
    /// a variable, Gmail's with a shadow, and a block inside a highlight from neither.
    static let outlookWithAVariable = HTMLSanitizer.sanitize(
        #"<p class="MsoNormal" style="color:var(--ink)">The robes are ready for collection on Friday.</p>"#)
    static let gmailWithAShadow = HTMLSanitizer.sanitize(
        #"<div class="gmail_default" style="text-shadow:0 0 1px #888888">Thursday suits the choir.</div>"#)
    static let blockInAHighlight = HTMLSanitizer.sanitize(
        #"<div><span style="background-color:rgb(255,255,0)">Crews meet at the boathouse<div>on Friday.</div></span></div>"#)

    @Test(arguments: [
        ("gmail-reply", WritingProgram.gmail),
        ("apple-mail", .appleMail),
        ("outlook-desktop", .outlook),
        ("outlook-web", .outlook),
        ("outlook-web-new", .outlook),
        ("newsletter-table-bgcolor", .other),
    ])
    func writingProgramIsReadFromItsMarkers(_ fixture: String, _ expected: WritingProgram) throws {
        #expect(WritingProgram(sanitisedHTML: try BodyFixtures.stored(fixture)) == expected)
    }

    /// Outlook on the web marks its paragraphs `elementToProof` and the header above a quoted
    /// message `divRplyFwdMsg`. Its mail is people's mail, so it is darkened.
    @Test(arguments: ["outlook-web", "outlook-web-new"])
    func outlookOnTheWebIsOutlookAndDarkened(_ fixture: String) throws {
        let html = try BodyFixtures.stored(fixture)
        #expect(WritingProgram(sanitisedHTML: html) == .outlook)
        #expect(BodyLookRule.look(ofSanitisedHTML: html) == .darkened)
    }

    @Test func eachOutlookOnTheWebMarkerIsEnough() {
        let paragraph = #"<div class="elementToProof">Yes.</div>"#
        let replyHeader = #"<div dir="ltr">Yes.</div><div id="divRplyFwdMsg" dir="ltr"><b>From:</b> Eva</div><div>Can we?</div>"#
        #expect(WritingProgram(sanitisedHTML: HTMLSanitizer.sanitize(paragraph)) == .outlook)
        #expect(WritingProgram(sanitisedHTML: HTMLSanitizer.sanitize(replyHeader)) == .outlook)
    }

    /// A reply quotes the mail it answers, markers and all: the program that wrote the outside wins.
    @Test func replyIsReadAsTheProgramThatWroteIt() {
        let gmailQuotingOutlook = #"<div dir="ltr">Yes.</div><div class="gmail_quote"><p class="MsoNormal">Can we?</p></div>"#
        let gmailQuotingOutlookWeb = #"<div dir="ltr">Yes.</div><div class="gmail_quote"><div class="elementToProof">Can we?</div></div>"#
        let appleQuotingGmail = #"<body style="-webkit-nbsp-mode: space">Yes.<blockquote type="cite"><div class="gmail_quote">Can we?</div></blockquote></body>"#
        #expect(WritingProgram(sanitisedHTML: HTMLSanitizer.sanitize(gmailQuotingOutlook)) == .gmail)
        #expect(WritingProgram(sanitisedHTML: HTMLSanitizer.sanitize(gmailQuotingOutlookWeb)) == .gmail)
        #expect(WritingProgram(sanitisedHTML: HTMLSanitizer.sanitize(appleQuotingGmail)) == .appleMail)
    }

    /// Plan call 5: `#F0F0F0` (luminance 0.87) keeps its colours now, and is counted near the line
    /// under the 0.85 luminance limit only.
    @Test func greyBetweenTheLuminanceLimitsIsCountedUnder085Only() throws {
        let rows = [
            try Self.row("near-line-grey", from: "Rowing Club"),
            try Self.row("near-line-grey", from: "Rowing Club"),
            try Self.row("near-white-body", from: "Ana Novak"),
            try Self.row("newsletter-table-bgcolor", from: "Garden Notes"),
            Self.plain(from: Self.bor),
        ]

        let text = BodyReport(rows: rows).text(sendersPerGroup: nil)

        #expect(Self.section(BodyReport.nearTheLineHeading, in: text) == [
            "       2  luminance limit 0.85: 0 darkened → own colours, 2 own colours → darkened",
            "       0  luminance limit 0.95: 0 darkened → own colours, 0 own colours → darkened",
            "       0  chroma limit 0.01: 0 darkened → own colours, 0 own colours → darkened",
            "       0  chroma limit 0.04: 0 darkened → own colours, 0 own colours → darkened",
        ])
        #expect(Self.section("Senders near the line, luminance limit 0.85 (all 1)", in: text) == ["       2  Rowing Club"])
        for whatIf in ["luminance limit 0.95", "chroma limit 0.01", "chroma limit 0.04"] {
            #expect(Self.section("Senders near the line, \(whatIf)", in: text) == ["          none"], "\(whatIf)")
        }
    }

    /// Each what-if moves one limit, one way: each colour here sits just across one of them.
    @Test func nearTheLineCountsEachWhatIfAndItsSenders() throws {
        let offers = EmailAddress(name: nil, address: "offers@example.test")
        let rows = [
            try Self.row("near-line-grey", from: "Rowing Club"),
            Self.painted("#F4F4F4", from: EmailAddress(name: "Hill Walkers", address: "walks@example.test")),
            Self.painted("#FFFAF0", from: EmailAddress(name: "Tea Room", address: "tea@example.test")),
            Self.painted("#FFF4E0", from: offers),
            Self.painted("#FFF4E0", from: offers),
            Self.painted("#FFF4E0", from: EmailAddress(name: "Book Club", address: "books@example.test")),
        ]
        let report = BodyReport(rows: rows)
        let all = report.text(sendersPerGroup: nil)

        #expect(Self.section(BodyReport.nearTheLineHeading, in: all) == [
            "       1  luminance limit 0.85: 0 darkened → own colours, 1 own colours → darkened",
            "       1  luminance limit 0.95: 1 darkened → own colours, 0 own colours → darkened",
            "       1  chroma limit 0.01: 1 darkened → own colours, 0 own colours → darkened",
            "       3  chroma limit 0.04: 0 darkened → own colours, 3 own colours → darkened",
        ])
        #expect(Self.section("Senders near the line, luminance limit 0.95 (all 1)", in: all) == ["       1  Hill Walkers"])
        #expect(Self.section("Senders near the line, chroma limit 0.01 (all 1)", in: all) == ["       1  Tea Room"])
        #expect(Self.section("Senders near the line, chroma limit 0.04 (all 2)", in: all) == [
            "       2  offers@example.test",
            "       1  Book Club",
        ])
        #expect(Self.section("Senders near the line, chroma limit 0.04 (1 of 2, most first)", in: report.text(sendersPerGroup: 1)) == [
            "       2  offers@example.test",
        ])
        #expect(!all.contains("walks@example.test") && !all.contains("books@example.test"))
    }

    /// RF-DM-5: over an invented store, the report holds no subject, no body text, no date and
    /// no address of a sender who has a name.
    @Test func printsNoSubjectBodyOrNamedAddress() throws {
        var store = try InventedStore()
        try store.add(from: Self.bor, subject: "Spring schedule", html: "gmail-reply")
        try store.add(from: EmailAddress(name: "Hana Kos", address: "hana@example.test"), subject: "Saturday photos", html: "apple-mail")
        try store.add(from: EmailAddress(name: "Marko Horvat", address: "marko@example.test"), subject: "Server migration window",
                      html: "outlook-desktop")
        try store.add(from: EmailAddress(name: "Garden Notes", address: "news@example.test"), subject: "Your frost warning",
                      html: "newsletter-table-bgcolor")
        try store.add(from: EmailAddress(name: "Oak & Fern Bakery", address: "receipts@example.test"), subject: "Your receipt",
                      html: "receipt-background-image")
        try store.add(from: EmailAddress(name: "Choir", address: "choir@example.test"), subject: "Rehearsals move east",
                      html: "media-prefers-dark")
        try store.add(from: Self.ana, subject: "Order of the spring work", plainText: "Could we meet on Thursday to settle it?")
        try store.add(from: EmailAddress(name: nil, address: "orders@example.test"), subject: "Order 41 shipped",
                      plainText: "Order 41 is on its way.")
        try store.add(from: EmailAddress(name: "Luka Zupan", address: "luka@example.test"), subject: "Ridge walk")
        try store.add(from: EmailAddress(name: "Tina Zajc", address: "tina@example.test"), subject: "November invoice",
                      html: "outlook-web")
        // Near the line: kept in its own colours now, darkened if the luminance limit came down to 0.85.
        try store.add(from: EmailAddress(name: "Rowing Club", address: "club@example.test"), subject: "Spring regatta",
                      html: "near-line-grey")
        try store.add(from: EmailAddress(name: nil, address: "regatta@example.test"), subject: "Regatta crews",
                      html: "near-line-grey")
        // Darkened by the rule, kept in its own colours by the rewrite (I3).
        try store.add(from: EmailAddress(name: "Nika Petek", address: "nika@example.test"), subject: "Choir robes",
                      sanitisedHTML: Self.outlookWithAVariable)

        let text = try BodyReportQueries(store.database).withRows { BodyReport(rows: $0) }.text(sendersPerGroup: nil)

        for subject in store.subjects { #expect(!text.contains(subject), "subject: \(subject)") }
        for sentence in [
            "Thursday at ten works for me", "The photos from Saturday are in the shared album",
            "The migration window on Sunday night is confirmed", "Frost arrives early this year",
            "Two sourdough loaves and a seeded rye", "The choir rehearses in the east hall",
            "Could we meet on Thursday", "Order 41 is on its way",
            "The November invoice is attached", "Entries for the spring regatta close on Friday", "Enter a crew",
            "The robes are ready for collection on Friday",
        ] {
            #expect(!text.contains(sentence), "body text: \(sentence)")
        }
        for address in [
            "ana@example.test", "bor@example.test", "news@example.test", "luka@example.test", "tina@example.test",
            "eva@example.test", "club@example.test", "club.example.test", "nika@example.test",
        ] {
            #expect(!text.contains(address), "the address of a sender with a name, or one in a body: \(address)")
        }
        #expect(!text.contains("2026"), "no date")
        #expect(text.contains("Ana Novak") && text.contains("Garden Notes"), "named senders show by name")
        #expect(text.contains("orders@example.test"), "a sender with no name shows by address")
        #expect(text.contains("       1  not downloaded yet"))
        #expect(Self.section("Senders near the line, luminance limit 0.85 (all 2)", in: text) == [
            "       1  regatta@example.test",
            "       1  Rowing Club",
        ], "near the line, by name, or by address when there is no name")
        #expect(Self.section("Senders, darkened by the rule but kept in own colours (all 1)", in: text) == ["       1  Nika Petek (Outlook)"])
        #expect(!text.contains("var(") && !text.contains("MsoNormal"), "no markup")
    }

    /// The lines under `heading`, up to the blank line that ends its section.
    static func section(_ heading: String, in text: String) -> [String]? {
        let lines = text.components(separatedBy: "\n")
        guard let start = lines.firstIndex(of: heading) else { return nil }
        return Array(lines[(start + 1)...].prefix { !$0.isEmpty })
    }
}

/// A database in memory holding invented mail, as a sync would leave it.
private struct InventedStore {
    let database: AppDatabase
    let store: MailStore
    let account = Account(id: UUID(), provider: .iCloud, serviceName: "iCloud", displayName: "Personal",
                          address: "you@example.test", colorHex: "#F09A1A", syncsMail: true, syncsCalendar: false)
    let inbox: Mailbox
    private(set) var subjects: [String] = []

    init() throws {
        database = try AppDatabase.inMemory()
        store = MailStore(database)
        inbox = Mailbox(id: UUID(), accountID: account.id, name: "INBOX", role: .inbox, providerID: "INBOX", unreadCount: 0)
        try store.save(account)
        try store.saveMailboxes([inbox], for: account.id)
    }

    /// One message, with its body downloaded when `html` names a fixture, `sanitisedHTML` is given
    /// or `plainText` is.
    mutating func add(from: EmailAddress, subject: String, html fixture: String? = nil, sanitisedHTML: String? = nil,
                      plainText: String? = nil) throws {
        subjects.append(subject)
        let uid = UUID().uuidString
        let incoming = IncomingMessage(
            remoteUID: uid, messageIDHeader: "<\(uid)@example.test>", inReplyTo: nil, references: [], providerThreadID: nil,
            from: from, to: [EmailAddress(name: nil, address: "you@example.test")], cc: [], subject: subject, snippet: "",
            date: Date(timeIntervalSince1970: 1_796_000_000), isRead: false, isFlagged: false,
            listUnsubscribe: nil, listUnsubscribePost: nil, listID: nil, authentication: nil)
        try store.apply(MailboxChanges(accountID: account.id, mailboxID: inbox.id, upserted: [incoming], removedRemoteUIDs: [],
                                       cursor: uid, resyncGeneration: nil, finishesResync: false))
        guard fixture != nil || sanitisedHTML != nil || plainText != nil else { return }
        let message = try #require(try store.snapshot().messages.first { $0.providerID == uid })
        let html = try fixture.map(BodyFixtures.stored) ?? sanitisedHTML
        try store.saveBody(MessageBody(id: UUID(), messageID: message.id, plainText: plainText, sanitizedHTML: html))
    }
}
