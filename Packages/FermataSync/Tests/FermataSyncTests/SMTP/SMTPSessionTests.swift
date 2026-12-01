import FermataCore
import Foundation
import Testing
@testable import FermataSync

/// Task 2.3: sending over SMTP, against scripted sessions shaped like iCloud's on port 465.
@Suite(.timeLimit(.minutes(1)))
struct SMTPSessionTests {
    static let address = "tadej@icloud.test"
    static let password = IMAPScript.password
    static let server = SMTPServerSettings.iCloud(address: address)

    static func message(_ body: String = "Hello", recipients: [String] = ["ana@example.test"]) -> OutgoingMessage {
        let bytes = Data("From: \(address)\r\nTo: ana@example.test\r\nSubject: Hi\r\nMessage-ID: <m1@icloud.test>\r\n\r\n\(body)\r\n".utf8)
        return OutgoingMessage(messageIDHeader: "<m1@icloud.test>", from: EmailAddress(name: nil, address: address),
                               recipients: recipients.map { EmailAddress(name: nil, address: $0) }, bytes: bytes)
    }

    static func greeting(size: Int = 28_319_744) -> [SMTPStep] {
        [.server("220 iCloud SMTP replay\r\n"), .client("EHLO"),
         .server("250-outbound.replay\r\n250-PIPELINING\r\n250-SIZE \(size)\r\n250-AUTH LOGIN PLAIN ATOKEN\r\n250-8BITMIME\r\n250 SMTPUTF8\r\n")]
    }

    static let signIn: [SMTPStep] = [.client("AUTH PLAIN"), .server("235 2.7.0 Authentication successful\r\n")]

    static func accepted(recipients: Int) -> [SMTPStep] {
        [.client("MAIL FROM:"), .server("250 2.1.0 OK\r\n")]
            + (0..<recipients).flatMap { _ in [SMTPStep.client("RCPT TO:"), .server("250 2.1.5 OK\r\n")] }
            + [.client("DATA"), .server("354 End data with <CR><LF>.<CR><LF>\r\n"), .data, .server("250 2.0.0 OK queued\r\n"),
               .client("QUIT"), .server("221 2.0.0 Bye\r\n"), .close]
    }

    func send(_ message: OutgoingMessage, _ connections: SMTPReplayConnections) async throws {
        try await SMTPSending.send(message, server: Self.server, password: Self.password, connector: connections.connector,
                                   clock: ContinuousClock())
    }

    func expectFailure(_ connections: SMTPReplayConnections, _ message: OutgoingMessage = message(),
                       _ check: (BackendError) -> Bool) async {
        do {
            try await send(message, connections)
            Issue.record("expected a failure")
        } catch let error as BackendError {
            #expect(check(error), "got \(error)")
        } catch {
            Issue.record("not a BackendError: \(error)")
        }
    }

    @Test func sendsOneMessage() async throws {
        let message = Self.message(recipients: ["ana@example.test", "luka@example.test", "hidden@example.test"])
        let connections = SMTPReplayConnections(Self.greeting() + Self.signIn + Self.accepted(recipients: 3))

        try await send(message, connections)

        let server = try #require(connections.servers.first)
        let lines = await server.clientLines
        #expect(lines.first == "EHLO [127.0.0.1]", "no host name leaves the Mac")
        let auth = try #require(lines.first { $0.uppercased().hasPrefix("AUTH PLAIN") })
        let decoded = Data(base64Encoded: String(auth.split(separator: " ").last ?? ""))
        #expect(decoded == Data([0] + Array(Self.address.utf8) + [0] + Array(Self.password.utf8)))
        #expect(lines.contains("MAIL FROM:<\(Self.address)> SIZE=\(message.bytes.count)"))
        #expect(lines.filter { $0.hasPrefix("RCPT TO:") }
            == ["RCPT TO:<ana@example.test>", "RCPT TO:<luka@example.test>", "RCPT TO:<hidden@example.test>"])
        #expect(await server.dataLines.joined(separator: "\r\n") + "\r\n" == String(decoding: message.bytes, as: UTF8.self))
        #expect(await server.unexpected.isEmpty)
    }

    @Test func dotStuffing() async throws {
        let message = Self.message("Line one\r\n.\r\n..two")
        let connections = SMTPReplayConnections(Self.greeting() + Self.signIn + Self.accepted(recipients: 1))

        try await send(message, connections)

        let data = await try #require(connections.servers.first).dataLines
        #expect(data.contains(".."))
        #expect(data.contains("...two"))
    }

    @Test func refusedSignInIsNeedsSignIn() async {
        let connections = SMTPReplayConnections(Self.greeting() + [
            .client("AUTH PLAIN"), .server("535 5.7.8 Authentication credentials invalid\r\n"), .close,
        ])
        await expectFailure(connections) { if case .needsSignIn = $0 { true } else { false } }
    }

    @Test func passwordIsInNoError() async {
        let connections = SMTPReplayConnections(Self.greeting() + [
            .client("AUTH PLAIN"), .server("535 5.7.8 Authentication credentials invalid\r\n"), .close,
        ])
        do {
            try await send(Self.message(), connections)
            Issue.record("expected a refusal")
        } catch {
            let encoded = Data([0] + Array(Self.address.utf8) + [0] + Array(Self.password.utf8)).base64EncodedString()
            for text in [String(describing: error), String(reflecting: error)] {
                #expect(!text.contains(Self.password) && !text.contains(encoded))
            }
        }
    }

    /// Over the size the server announced: nothing is sent, and the reason names the limit.
    @Test func tooLargeIsPermanent() async {
        let connections = SMTPReplayConnections(Self.greeting(size: 100) + Self.signIn + [
            .client("QUIT"), .server("221 2.0.0 Bye\r\n"), .close,
        ])
        await expectFailure(connections, Self.message(String(repeating: "x", count: 200))) {
            if case .permanent(let underlying) = $0 { underlying is SMTPError } else { false }
        }
        #expect(OutboxFailure.reason(for: SMTPError.tooLarge(limit: 28_319_744, service: "iCloud"))
            == "This message is larger than iCloud accepts (27 MB).")
    }

    @Test func sizeRefusedAfterDataIsPermanent() async {
        let connections = SMTPReplayConnections(Self.greeting() + Self.signIn + [
            .client("MAIL FROM:"), .server("250 2.1.0 OK\r\n"), .client("RCPT TO:"), .server("250 2.1.5 OK\r\n"),
            .client("DATA"), .server("354 Go ahead\r\n"), .data, .server("552 5.3.4 Message size exceeds fixed limit\r\n"), .close,
        ])
        await expectFailure(connections) {
            if case .permanent(let underlying) = $0, case .tooLarge = underlying as? SMTPError { true } else { false }
        }
    }

    @Test func busyServerIsTransient() async {
        let connections = SMTPReplayConnections([.server("421 4.7.0 Try again later\r\n"), .close])
        await expectFailure(connections) { if case .transient = $0 { true } else { false } }
    }

    @Test func refusedRecipientIsPermanent() async {
        let connections = SMTPReplayConnections(Self.greeting() + Self.signIn + [
            .client("MAIL FROM:"), .server("250 2.1.0 OK\r\n"), .client("RCPT TO:"), .server("550 5.1.1 No such user\r\n"), .close,
        ])
        await expectFailure(connections) { if case .permanent = $0 { true } else { false } }
    }
}
