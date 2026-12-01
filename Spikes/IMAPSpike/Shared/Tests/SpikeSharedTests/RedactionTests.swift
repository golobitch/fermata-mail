import SpikeShared
import Testing

/// The live report must carry shape, never content (task 1.3, step 5).
struct RedactionTests {
    @Test func quotedStringsBecomeLengths() {
        #expect(Redact.text(#"* LIST () "/" "Holiday plans""#) == #"* LIST () "<1 chars>" "<13 chars>""#)
    }

    @Test func literalsAreDropped() {
        #expect(Redact.text("* 3 FETCH (BODY[HEADER] {42}\r\nSubject: Dinner with Maja\r\n)") == "* 3 FETCH (BODY[HEADER] {literal, redacted}")
    }

    @Test func addressesAndCredentialsAreDropped() {
        let line = "A2 AUTHENTICATE PLAIN AHVzZXJAZXhhbXBsZS5jb20Ac2VjcmV0 failed for someone@icloud.com"
        let redacted = Redact.text(line)
        #expect(!redacted.contains("AHVzZXJ"))
        #expect(!redacted.contains("someone@icloud.com"))
    }

    @Test func messageIDIsReadFromFoldedHeaders() {
        #expect(messageIDHeader(in: Array("Message-ID:\r\n <one@replay.test>\r\n\r\n".utf8)) == "<one@replay.test>")
        #expect(messageIDHeader(in: Array("Subject: hi\r\n\r\n".utf8)) == nil)
    }
}

/// After the owner's first live run (2026-12-01): six refused sign-ins, and a report that hid why.
struct SignInTests {
    @Test func responseCodesStayReadable() {
        #expect(Redact.text("no([AUTHENTICATIONFAILED] Authentication Failed)") == "no([AUTHENTICATIONFAILED] Authentication Failed)")
    }

    @Test(arguments: ["abcd-efgh-ijkl-mnop", "abcdefghijklmnop"])
    func appSpecificPasswordShapeIsRecognised(_ password: String) {
        #expect(LiveRun.looksLikeAppSpecificPassword(password))
    }

    @Test(arguments: ["Correct-Horse-9!", "abcd-efgh-ijkl-mno", "ABCD-EFGH-IJKL-MNOP1", ""])
    func otherPasswordsAreFlagged(_ password: String) {
        #expect(!LiveRun.looksLikeAppSpecificPassword(password))
    }

    @Test func plainOfferedMeansNoLoginRetry() async {
        let session = RefusingSession()
        await #expect(throws: SpikeError.self) {
            _ = try await LiveRun.signIn(session, address: "someone@example.test", local: "someone", password: "x",
                                         capabilities: ["IMAP4REV1", "AUTH=PLAIN"], log: { _ in })
        }
        #expect(await session.attempts == ["PLAIN someone@example.test", "PLAIN someone"])
    }
}

/// A session whose server refuses every sign-in.
actor RefusingSession: SpikeSession {
    private(set) var attempts: [String] = []

    func capabilities() async throws -> [String] { [] }
    func authenticatePlain(user: String, password: String) async throws {
        attempts.append("PLAIN \(user)")
        throw SpikeError.commandFailed("no([AUTHENTICATIONFAILED] Authentication Failed)")
    }
    func login(user: String, password: String) async throws {
        attempts.append("LOGIN \(user)")
        throw SpikeError.commandFailed("no([AUTHENTICATIONFAILED] Authentication Failed)")
    }
    func enableQResync() async throws -> [String] { [] }
    func listMailboxes() async throws -> [String] { [] }
    func select(_ mailbox: String) async throws -> MailboxStatus { MailboxStatus() }
    func fetchHeaders(sequence: ClosedRange<Int>) async throws -> [FetchedMessage] { [] }
    func fetchChanged(since modSeq: UInt64) async throws -> [FetchedMessage] { [] }
    func idle(for duration: Duration, onEvent: @escaping @Sendable (IdleEvent) -> Void) async throws {}
    func logout() async throws {}
}
