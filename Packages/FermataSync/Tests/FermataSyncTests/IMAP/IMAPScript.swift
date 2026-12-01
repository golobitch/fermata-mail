import Foundation

/// Script pieces shaped like iCloud's answers in the task 1.3 spike. All content is made up.
enum IMAPScript {
    static let capabilities = "IMAP4rev1 SASL-IR AUTH=PLAIN IDLE CONDSTORE QRESYNC ENABLE UIDPLUS ESEARCH ID LIST-STATUS"
    static let password = "abcd-efgh-ijkl-mnop"

    /// Greeting, sign-in, CAPABILITY and ENABLE QRESYNC answered without ENABLED (iCloud).
    static var signIn: [ReplayStep] {
        [
            .server("* OK [CAPABILITY IMAP4rev1 SASL-IR AUTH=PLAIN] Replay ready\r\n"),
            .client("AUTHENTICATE PLAIN"),
            .server("<tag> OK Authenticated\r\n"),
            .client("CAPABILITY"),
            .server("* CAPABILITY \(capabilities)\r\n"),
            .server("<tag> OK CAPABILITY completed\r\n"),
            .client("ENABLE"),
            .server("<tag> OK ENABLE completed\r\n"),
        ]
    }

    static func list(_ entries: [(flags: String, name: String)]) -> [ReplayStep] {
        [.client("LIST")] + entries.map { .server("* LIST (\($0.flags)) \"/\" \"\($0.name)\"\r\n") }
            + [.server("<tag> OK LIST completed\r\n")]
    }

    static func select(validity: UInt32 = 1_435_182_702, next: UInt32, modSeq: UInt64 = 1000, exists: Int) -> [ReplayStep] {
        [
            .client("SELECT"),
            .server("* \(exists) EXISTS\r\n"),
            .server("* OK [UIDVALIDITY \(validity)] UIDs valid\r\n"),
            .server("* OK [UIDNEXT \(next)] Predicted next UID\r\n"),
            .server("* OK [HIGHESTMODSEQ \(modSeq)] Highest\r\n"),
            .server("<tag> OK [READ-WRITE] SELECT completed\r\n"),
        ]
    }

    static func search(_ ranges: String) -> [ReplayStep] {
        [.client("SEARCH"), .server("* ESEARCH (TAG \"<tag>\") UID ALL \(ranges)\r\n"), .server("<tag> OK SEARCH completed\r\n")]
    }

    struct Mail {
        var uid: UInt32
        var messageID: String
        var subject: String = "Hello"
        var from = "Ana Novak <ana@example.test>"
        var flags = "\\Seen"
        var extraHeaders = ""
        var date: String? = "Thu, 3 Dec 2026 14:00:00 +0100"
    }

    static func fetchHeaders(_ mails: [Mail], modSeq: UInt64 = 1000) -> [ReplayStep] {
        var steps: [ReplayStep] = [.client("FETCH")]
        for (index, mail) in mails.enumerated() {
            var header = "From: \(mail.from)\r\nTo: you@example.test\r\nSubject: \(mail.subject)\r\nMessage-ID: \(mail.messageID)\r\n"
            if let date = mail.date { header += "Date: \(date)\r\n" }
            header += mail.extraHeaders + "\r\n"
            steps.append(.server(
                "* \(index + 1) FETCH (UID \(mail.uid) FLAGS (\(mail.flags)) MODSEQ (\(modSeq)) INTERNALDATE \"02-Dec-2026 09:00:00 +0000\" "
                    + "RFC822.SIZE 2048 BODY[HEADER.FIELDS (FROM TO CC SUBJECT DATE MESSAGE-ID IN-REPLY-TO REFERENCES LIST-ID LIST-UNSUBSCRIBE LIST-UNSUBSCRIBE-POST AUTHENTICATION-RESULTS)] "
                    + "{\(header.utf8.count)}\r\n\(header))\r\n"))
        }
        steps.append(.server("<tag> OK FETCH completed\r\n"))
        return steps
    }
}
