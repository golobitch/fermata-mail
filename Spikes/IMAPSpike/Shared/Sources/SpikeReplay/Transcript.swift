/// One step of a replayed IMAP session.
public enum ReplayStep: Sendable {
    /// Bytes the server sends. `<tag>` becomes the tag of the last scripted client command.
    case server(String)
    /// The command the client must send next, matched on its name ("CAPABILITY", "UID FETCH",
    /// "DONE"). Other commands the client sends first are answered with a plain OK and recorded.
    case client(String)
    /// The server closes the connection.
    case close
}

/// The synthetic session of task 1.3, step 2. No real mail: every value is made up.
public enum Transcript {
    public static let uidValidity: UInt32 = 1_700_000_000
    public static let uidNext: UInt32 = 4242
    public static let highestModSeq: UInt64 = 99_001
    public static let exists = 4242
    public static let existsDuringIdle = 4243
    public static let messageIDs = ["<one@replay.test>", "<two@replay.test>", "<three@replay.test>"]

    public static var session: [ReplayStep] {
        var steps: [ReplayStep] = [
            .server("* OK [CAPABILITY IMAP4rev1 SASL-IR AUTH=PLAIN] Fermata replay server ready\r\n"),
            .client("CAPABILITY"),
            .server("* CAPABILITY IMAP4rev1 SASL-IR AUTH=PLAIN IDLE CONDSTORE QRESYNC ENABLE UIDPLUS ESEARCH ID LIST-STATUS\r\n"),
            .server("<tag> OK CAPABILITY completed\r\n"),
            .client("AUTHENTICATE PLAIN"),
            .server("<tag> OK [CAPABILITY IMAP4rev1 IDLE CONDSTORE QRESYNC ENABLE UIDPLUS ESEARCH ID LIST-STATUS] Authenticated\r\n"),
            .client("SELECT"),
            .server("* FLAGS (\\Answered \\Flagged \\Deleted \\Seen \\Draft)\r\n"),
            .server("* OK [PERMANENTFLAGS (\\Answered \\Flagged \\Deleted \\Seen \\Draft \\*)] Flags permitted\r\n"),
            .server("* \(exists) EXISTS\r\n"),
            .server("* 0 RECENT\r\n"),
            .server("* OK [UIDVALIDITY \(uidValidity)] UIDs valid\r\n"),
            .server("* OK [UIDNEXT \(uidNext)] Predicted next UID\r\n"),
            .server("* OK [HIGHESTMODSEQ \(highestModSeq)] Highest\r\n"),
            .server("<tag> OK [READ-WRITE] SELECT completed\r\n"),
            .client("FETCH"),
        ]
        for (offset, id) in messageIDs.enumerated() {
            let sequence = exists - messageIDs.count + 1 + offset
            let uid = Int(uidNext) - messageIDs.count + offset
            let structure = offset == messageIDs.count - 1 ? bigBodyStructure : plainBodyStructure
            let header = "Message-ID: \(id)\r\n\r\n"
            steps.append(.server(
                "* \(sequence) FETCH (UID \(uid) FLAGS (\\Seen) MODSEQ (\(highestModSeq - UInt64(2 - offset))) "
                    + "BODYSTRUCTURE \(structure) BODY[HEADER.FIELDS (MESSAGE-ID)] {\(header.utf8.count)}\r\n\(header))\r\n"))
        }
        steps += [
            .server("<tag> OK FETCH completed\r\n"),
            .client("IDLE"),
            .server("+ idling\r\n"),
            .server("* \(existsDuringIdle) EXISTS\r\n"),
            .server("* BYE Replay server closing the idle connection\r\n"),
            .close,
        ]
        return steps
    }

    /// IDLE that the client ends itself: after DONE, the server answers with IDLE's tag.
    public static var idleThenDone: [ReplayStep] {
        [
            .server("* OK [CAPABILITY IMAP4rev1 IDLE] Fermata replay server ready\r\n"),
            .client("IDLE"),
            .server("+ idling\r\n"),
            .server("* 4243 EXISTS\r\n"),
            .client("DONE"),
            .server("<tag> OK IDLE terminated\r\n"),
        ]
    }

    static let plainBodyStructure = "(\"TEXT\" \"PLAIN\" (\"CHARSET\" \"UTF-8\") NIL NIL \"7BIT\" 12 1 NIL NIL NIL NIL)"

    /// A multipart/mixed BODYSTRUCTURE with 80 attachments: about 17 KiB on one line, over the
    /// 8 KiB a default swift-nio-imap client handler accepts (issue #895).
    public static let bigBodyStructure: String = {
        var parts = "(\"TEXT\" \"PLAIN\" (\"CHARSET\" \"UTF-8\") NIL NIL \"7BIT\" 12 1 NIL NIL NIL NIL)"
        for index in 1...80 {
            let name = "attachment-\(index)-quarterly-figures-and-supporting-material.pdf"
            parts += "(\"APPLICATION\" \"PDF\" (\"NAME\" \"\(name)\") NIL NIL \"BASE64\" 1024 NIL "
                + "(\"ATTACHMENT\" (\"FILENAME\" \"\(name)\")) NIL NIL)"
        }
        return "(\(parts) \"MIXED\" (\"BOUNDARY\" \"replay-boundary\") NIL NIL NIL)"
    }()
}
