import FermataCore
import Foundation
import Testing
@testable import FermataSync

/// Task 2.3: flags, moves, drafts and sending over IMAP and SMTP, against scripted sessions
/// shaped like iCloud's (no MOVE capability).
@Suite(.timeLimit(.minutes(1)))
struct IMAPWriteTests {
    static let validity: UInt32 = 1_435_182_702
    static let address = "tadej@icloud.test"

    static func ref(_ uid: UInt32, _ mailbox: String = "INBOX", validity: UInt32 = validity) -> RemoteMessage.ID {
        RemoteMessage.ID(rawValue: "\(validity)-\(uid)-\(mailbox)")
    }

    static let mailboxes = IMAPScript.list([
        ("\\HasNoChildren", "INBOX"), ("\\HasNoChildren", "Archive"), ("\\HasNoChildren", "Drafts"),
        ("\\HasNoChildren", "Sent Messages"), ("\\HasNoChildren", "Deleted Messages"),
    ])

    static func signIn(capabilities: String = IMAPScript.capabilities) -> [ReplayStep] {
        [
            .server("* OK [CAPABILITY IMAP4rev1 SASL-IR AUTH=PLAIN] Replay ready\r\n"),
            .client("AUTHENTICATE PLAIN"), .server("<tag> OK Authenticated\r\n"),
            .client("CAPABILITY"), .server("* CAPABILITY \(capabilities)\r\n"), .server("<tag> OK CAPABILITY completed\r\n"),
            .client("ENABLE"), .server("<tag> OK ENABLE completed\r\n"),
        ]
    }

    static func select(validity: UInt32 = validity) -> [ReplayStep] {
        IMAPScript.select(validity: validity, next: 100, exists: 10)
    }

    static func search(_ found: String?) -> [ReplayStep] {
        [.client("SEARCH"), .server("* ESEARCH (TAG \"<tag>\") UID\(found.map { " ALL \($0)" } ?? "")\r\n"),
         .server("<tag> OK SEARCH completed\r\n")]
    }

    static func ok(_ command: String) -> [ReplayStep] {
        [.client(command), .server("<tag> OK \(command) completed\r\n")]
    }

    func backend(_ connections: ReplayConnections, smtp: SMTPReplayConnections = SMTPReplayConnections(),
                 clock: any Clock<Duration> = ContinuousClock()) -> IMAPBackend {
        IMAPBackend(accountID: UUID(), server: .iCloud(address: Self.address), password: { IMAPScript.password },
                    connector: connections.connector, smtp: .iCloud(address: Self.address), smtpConnector: smtp.connector, clock: clock)
    }

    func lines(_ connections: ReplayConnections) async -> [String] {
        guard let server = connections.servers.first else { return [] }
        return await server.clientLines
    }

    static func outgoing() -> OutgoingMessage {
        OutgoingMessage(messageIDHeader: "<m1@icloud.test>", from: EmailAddress(name: nil, address: address),
                        recipients: [EmailAddress(name: nil, address: "ana@example.test")],
                        bytes: Data("From: \(address)\r\nMessage-ID: <m1@icloud.test>\r\nSubject: Hi\r\n\r\nHello\r\n".utf8))
    }

    // MARK: Flags

    @Test func flagsAreSetSilently() async throws {
        // Each action selects its mailbox again, to read UIDVALIDITY fresh.
        let connections = ReplayConnections(Self.signIn() + Self.select() + Self.ok("STORE") + Self.select() + Self.ok("STORE"))
        let backend = backend(connections)

        try await backend.apply(.setFlagged(true, [Self.ref(7)]))
        try await backend.apply(.setSeen(false, [Self.ref(7)]))

        let sent = await lines(connections)
        #expect(sent.contains { $0.hasSuffix("UID STORE 7 +FLAGS.SILENT (\\Flagged)") })
        #expect(sent.contains { $0.hasSuffix("UID STORE 7 -FLAGS.SILENT (\\Seen)") })
    }

    /// Final review C1: the sync worker, the outbox runner and part fetches share one backend.
    /// Two callers at once still send one command sequence at a time on its one connection.
    @Test func concurrentCallersTakeTurns() async throws {
        let connections = ReplayConnections(Self.signIn()
            + Self.select() + Self.ok("STORE")
            + IMAPScript.select(validity: Self.validity, next: 50, exists: 5) + Self.ok("STORE"))
        let backend = backend(connections)

        async let first: Void = backend.apply(.setFlagged(true, [Self.ref(7)]))
        async let second: Void = backend.apply(.setSeen(true, [Self.ref(9, "Archive")]))
        _ = try await (first, second)

        let sent = await lines(connections)
        #expect(sent.filter { $0.contains(" STORE ") }.count == 2)
        #expect(await connections.servers.first?.unscripted == [])
    }

    // MARK: Moves

    @Test func moveWithoutMOVECopiesThenExpunges() async throws {
        let connections = ReplayConnections(
            Self.signIn() + Self.select() + IMAPScript.fetchHeaders([.init(uid: 7, messageID: "<m7@example.test>")])
                + Self.select() + Self.search(nil)
                + Self.select() + Self.ok("COPY") + Self.ok("STORE") + Self.ok("EXPUNGE"))

        try await backend(connections).apply(.move([Self.ref(7)], to: RemoteMailbox.ID(rawValue: "Archive")))

        let sent = await lines(connections)
        #expect(sent.contains { $0.contains("UID COPY 7 ") && $0.contains("Archive") })
        #expect(sent.contains { $0.hasSuffix("UID STORE 7 +FLAGS.SILENT (\\Deleted)") })
        #expect(sent.contains { $0.hasSuffix("UID EXPUNGE 7") })
        #expect(sent.contains { $0.contains("SEARCH") && $0.contains("<m7@example.test>") })
        #expect(await connections.servers.first?.unscripted == [])
    }

    /// RF2-2: a replay after the copy was made doesn't copy again.
    @Test func moveSkipsTheCopyWhenTheDestinationHasIt() async throws {
        let connections = ReplayConnections(
            Self.signIn() + Self.select() + IMAPScript.fetchHeaders([.init(uid: 7, messageID: "<m7@example.test>")])
                + Self.select() + Self.search("31")
                + Self.select() + Self.ok("STORE") + Self.ok("EXPUNGE"))

        try await backend(connections).apply(.move([Self.ref(7)], to: RemoteMailbox.ID(rawValue: "Archive")))

        let sent = await lines(connections)
        #expect(!sent.contains { $0.contains(" COPY ") })
        #expect(sent.contains { $0.hasSuffix("UID EXPUNGE 7") }, "the move still finishes")
        #expect(await connections.servers.first?.unscripted == [])
    }

    /// RF2-4: archived or deleted on the phone first. Nothing to move, and no error.
    @Test func moveOfAGoneMessageIsDone() async throws {
        let connections = ReplayConnections(Self.signIn() + Self.select() + [.client("FETCH"), .server("<tag> OK FETCH completed\r\n")])

        try await backend(connections).apply(.move([Self.ref(7)], to: RemoteMailbox.ID(rawValue: "Archive")))

        let sent = await lines(connections)
        #expect(!sent.contains { $0.contains(" COPY ") || $0.contains(" STORE ") || $0.contains(" EXPUNGE ") })
    }

    /// A UID from before a UIDVALIDITY change may name another message now: it is left alone.
    @Test func staleCopyIsLeftAlone() async throws {
        let connections = ReplayConnections(Self.signIn() + Self.select(validity: 99))

        try await backend(connections).apply(.move([Self.ref(7)], to: RemoteMailbox.ID(rawValue: "Archive")))
        try await backend(ReplayConnections(Self.signIn() + Self.select(validity: 99))).apply(.setFlagged(true, [Self.ref(7)]))

        let sent = await lines(connections)
        #expect(!sent.contains { $0.contains(" FETCH ") || $0.contains(" COPY ") || $0.contains(" STORE ") })
    }

    @Test func moveUsesMOVEWhenAdvertised() async throws {
        let connections = ReplayConnections(Self.signIn(capabilities: IMAPScript.capabilities + " MOVE") + Self.select() + Self.ok("MOVE"))

        try await backend(connections).apply(.move([Self.ref(7)], to: RemoteMailbox.ID(rawValue: "Archive")))

        let sent = await lines(connections)
        #expect(sent.contains { $0.contains("UID MOVE 7 ") })
        #expect(!sent.contains { $0.contains(" COPY ") })
    }

    // MARK: Drafts

    @Test func draftReplacesOlderCopies() async throws {
        let draft = Data("From: \(Self.address)\r\nMessage-ID: <d1@icloud.test>\r\nSubject: Draft\r\n\r\nWork in progress\r\n".utf8)
        let connections = ReplayConnections(
            Self.signIn() + Self.mailboxes
                + [.client("APPEND"), .server("+ Ready for literal data\r\n"), .literal, .server("<tag> OK [APPENDUID 1 12] APPEND completed\r\n")]
                + Self.select() + Self.search("5,12") + Self.ok("STORE") + Self.ok("EXPUNGE"))

        try await backend(connections).apply(.saveDraft(draft, messageIDHeader: "<d1@icloud.test>"))

        let sent = await lines(connections)
        #expect(sent.contains { $0.contains("APPEND") && $0.contains("Drafts") && $0.contains("\\Draft") })
        #expect(await connections.servers.first?.literals.first == ["From: \(Self.address)", "Message-ID: <d1@icloud.test>", "Subject: Draft", "", "Work in progress"])
        #expect(sent.contains { $0.hasSuffix("UID STORE 5 +FLAGS.SILENT (\\Deleted)") })
        #expect(sent.contains { $0.hasSuffix("UID EXPUNGE 5") })
    }

    // MARK: Sending

    /// RF-1: Sent already holds the Message-ID, so nothing is sent again.
    @Test func sentCopyFoundMeansNotSentAgain() async throws {
        let connections = ReplayConnections(Self.signIn() + Self.mailboxes + Self.select() + Self.search("42"))
        let smtp = SMTPReplayConnections()

        let copy = try await backend(connections, smtp: smtp).send(Self.outgoing())

        #expect(copy == Self.ref(42, "Sent Messages"))
        #expect(smtp.opened == 0)
    }

    static var smtpSession: [SMTPStep] {
        SMTPSessionTests.greeting() + SMTPSessionTests.signIn + SMTPSessionTests.accepted(recipients: 1)
    }

    @Test func sendFindsTheServersOwnCopy() async throws {
        let connections = ReplayConnections(Self.signIn() + Self.mailboxes + Self.select() + Self.search(nil)
            + Self.select() + Self.search("43"))
        let smtp = SMTPReplayConnections(Self.smtpSession)
        let clock = ManualClock()
        let backend = backend(connections, smtp: smtp, clock: clock)

        let sending = Task { try await backend.send(Self.outgoing()) }
        #expect(try await eventually("waiting for the copy") { clock.hasSleeper(endingIn: .seconds(1)) })
        clock.advance(by: .seconds(1))

        #expect(try await sending.value == Self.ref(43, "Sent Messages"))
        #expect(smtp.opened == 1)
        #expect(await !lines(connections).contains { $0.contains("APPEND") })
    }

    @Test func sendAppendsWhenTheServerKeepsNoCopy() async throws {
        let checks = (0..<5).flatMap { _ in Self.select() + Self.search(nil) }
        let connections = ReplayConnections(Self.signIn() + Self.mailboxes + Self.select() + Self.search(nil) + checks
            + [.client("APPEND"), .server("+ Ready for literal data\r\n"), .literal, .server("<tag> OK APPEND completed\r\n")]
            + Self.select() + Self.search("44"))
        let smtp = SMTPReplayConnections(Self.smtpSession)
        let clock = ManualClock()
        let backend = backend(connections, smtp: smtp, clock: clock)

        let sending = Task { try await backend.send(Self.outgoing()) }
        for _ in 0..<5 {
            #expect(try await eventually("waiting for the copy") { clock.hasSleeper(endingIn: .seconds(1)) })
            clock.advance(by: .seconds(1))
        }

        #expect(try await sending.value == Self.ref(44, "Sent Messages"))
        #expect(await lines(connections).contains { $0.contains("APPEND") && $0.contains("Sent Messages") })
    }

    /// Final review I2: SMTP accepted the message, then the connection dropped while the copy in
    /// Sent was looked for. The retry finishes the copy and never sends again.
    @Test func sendIsNotRepeatedAfterTheCopyFails() async throws {
        let checks = (0..<5).flatMap { _ in Self.select() + Self.search(nil) }
        let connections = ReplayConnections(
            Self.signIn() + Self.mailboxes + Self.select() + Self.search(nil) + [.client("SELECT"), .transportError],
            Self.signIn() + Self.mailboxes + Self.select() + Self.search(nil) + checks
                + [.client("APPEND"), .server("+ Ready for literal data\r\n"), .literal, .server("<tag> OK APPEND completed\r\n")]
                + Self.select() + Self.search("44"))
        let smtp = SMTPReplayConnections(Self.smtpSession)
        let clock = ManualClock()
        let backend = backend(connections, smtp: smtp, clock: clock)

        let first = Task { try await backend.send(Self.outgoing()) }
        #expect(try await eventually("waiting for the copy") { clock.hasSleeper(endingIn: .seconds(1)) })
        clock.advance(by: .seconds(1))
        await #expect(throws: BackendError.self) { try await first.value }

        let second = Task { try await backend.send(Self.outgoing()) }
        for _ in 0..<5 {
            #expect(try await eventually("waiting for the copy") { clock.hasSleeper(endingIn: .seconds(1)) })
            clock.advance(by: .seconds(1))
        }

        #expect(try await second.value == Self.ref(44, "Sent Messages"))
        #expect(smtp.opened == 1, "sent once")
    }
}
