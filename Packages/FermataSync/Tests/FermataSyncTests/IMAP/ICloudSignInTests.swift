import FermataCore
import Foundation
import Testing
@testable import FermataSync

/// Task 1.9: the Add iCloud account sheet checks the password before saving anything.
@Suite(.timeLimit(.minutes(1)))
struct ICloudSignInTests {
    static let greeting = ReplayStep.server("* OK [CAPABILITY IMAP4rev1 SASL-IR AUTH=PLAIN] Replay ready\r\n")

    @Test func verifySignsInAndLogsOut() async throws {
        let connections = ReplayConnections([
            Self.greeting, .client("AUTHENTICATE PLAIN"), .server("<tag> OK Authenticated\r\n"),
            .client("LOGOUT"), .server("* BYE Logging out\r\n"), .server("<tag> OK LOGOUT completed\r\n"),
        ])
        try await ICloudSignIn.verify(address: "ana@icloud.test", password: IMAPScript.password, connector: connections.connector)
        let lines = await connections.servers[0].clientLines
        #expect(lines.contains { $0.uppercased().hasSuffix("LOGOUT") })
    }

    @Test func refusedPasswordNeedsSignIn() async throws {
        let connections = ReplayConnections([
            Self.greeting, .client("AUTHENTICATE PLAIN"), .server("<tag> NO [AUTHENTICATIONFAILED] Authentication Failed\r\n"),
        ])
        do {
            try await ICloudSignIn.verify(address: "ana@icloud.test", password: "wrong", connector: connections.connector)
            Issue.record("expected needsSignIn")
        } catch let error as BackendError {
            guard case .needsSignIn = error else { Issue.record("got \(error)"); return }
        }
    }

    @Test func unreachableServerIsTransient() async throws {
        let connector = IMAPConnector.channel(open: { throw IMAPTestError.noMoreConnections }, ready: { _ in })
        do {
            try await ICloudSignIn.verify(address: "ana@icloud.test", password: IMAPScript.password, connector: connector)
            Issue.record("expected transient")
        } catch let error as BackendError {
            guard case .transient = error else { Issue.record("got \(error)"); return }
        }
    }
}
