import FermataCore
import Foundation

/// Invented mail for the summary tests: made-up people at `example.test`, one thread at a time.
enum SummaryTestMail {
    static let account = UUID()
    static let thread = UUID()
    static let inbox = Mailbox(id: UUID(), accountID: account, name: "Inbox", role: .inbox, providerID: "INBOX", unreadCount: 0)
    static let sent = Mailbox(id: UUID(), accountID: account, name: "Sent", role: .sent, providerID: "Sent", unreadCount: 0)
    static let drafts = Mailbox(id: UUID(), accountID: account, name: "Drafts", role: .drafts, providerID: "Drafts", unreadCount: 0)
    static let archive = Mailbox(id: UUID(), accountID: account, name: "Archive", role: .archive, providerID: "Archive", unreadCount: 0)
    static let trash = Mailbox(id: UUID(), accountID: account, name: "Trash", role: .trash, providerID: "Trash", unreadCount: 0)
    static let junk = Mailbox(id: UUID(), accountID: account, name: "Junk", role: .junk, providerID: "Junk", unreadCount: 0)
    static let mailboxes = [inbox, sent, drafts, archive, trash, junk]

    static let reader = EmailAddress(name: "Nina Kralj", address: "nina@example.test")
    static let hana = EmailAddress(name: "Hana Kos", address: "hana@example.test")
    static let luka = EmailAddress(name: "Luka Zupan", address: "luka@example.test")
    static let timeZone = TimeZone(identifier: "Europe/Ljubljana")!

    /// One message of the thread with its stored text; `text: nil` means no text is stored yet.
    struct Mail {
        var message: Message
        var text: String?
    }

    static func mail(_ from: EmailAddress, _ date: String, in mailboxes: [Mailbox] = [inbox], _ text: String?) -> Mail {
        let message = Message(
            id: UUID(), accountID: account, threadID: thread, mailboxIDs: mailboxes.map(\.id), providerID: UUID().uuidString,
            messageIDHeader: "<\(UUID().uuidString)@example.test>", from: from, to: [reader], cc: [],
            subject: "Pricing page copy", snippet: "", date: ISO8601DateFormatter().date(from: date)!,
            isRead: true, isFlagged: false
        )
        return Mail(message: message, text: text)
    }

    static func prepare(_ mails: [Mail]) -> SummaryText {
        var bodies: [UUID: MessageBody] = [:]
        for mail in mails {
            guard let text = mail.text else { continue }
            bodies[mail.message.id] = MessageBody(id: UUID(), messageID: mail.message.id, plainText: text, sanitizedHTML: nil)
        }
        return SummaryText.make(thread: mails.map(\.message), bodies: bodies, mailboxes: mailboxes, reader: reader)
    }

    /// How often `sentence` appears in all the prepared text together.
    static func occurrences(of sentence: String, in text: SummaryText) -> Int {
        text.entries.map { $0.text.components(separatedBy: sentence).count - 1 }.reduce(0, +)
    }

    // MARK: A first message and its sentences, quoted by the replies below

    static let draftSentences = [
        "I went through the second draft of the pricing page.",
        "Two sections still read like a spec sheet: Limits and Add-ons.",
        "Can you rewrite those two by Wednesday?",
        "Then we publish on Thursday.",
    ]

    static let firstMessage = """
        Hi Nina,

        I went through the second draft of the pricing page. Two sections still read like a spec sheet: Limits and Add-ons.

        Can you rewrite those two by Wednesday? Then we publish on Thursday.

        Hana
        """

    static let reply = "Thanks, Hana. I will send both sections on Wednesday morning."

    /// `firstMessage` with each line marked as quoted.
    static var quotedFirstMessage: String {
        firstMessage.split(separator: "\n", omittingEmptySubsequences: false)
            .map { $0.isEmpty ? ">" : "> \($0)" }
            .joined(separator: "\n")
    }
}
