import NIOCore
import NIOEmbedded
import NIOIMAP
import SpikeB
import SpikeReplay
import SpikeShared
import Testing
@testable import SwiftMail

/// Task 1.3, step 2: candidate B replays the synthetic session without a socket. SwiftMail has no
/// public seam for this; the test uses the internal hooks its own tests use (`@testable`).
@Suite(.timeLimit(.minutes(1)))
struct ReplayTests {
    @Test func replaysTheSession() async throws {
        let channel = NIOAsyncTestingChannel()
        try await channel.connect(to: SocketAddress(ipAddress: "127.0.0.1", port: 993))
        let replayServer = ReplayServer(channel: channel)
        let server = SwiftMail.IMAPServer(host: "localhost", port: 143, useTLS: false)
        let connection = await server.primaryConnection
        connection.replaceConnectForTesting {
            try await channel.pipeline.addHandler(IMAPClientHandler(maximumBufferSize: 1 << 20))
            try await channel.pipeline.addHandler(connection.duplexLogger)
            try await channel.pipeline.addHandler(connection.responseBuffer)
            connection.replaceChannelForTesting(channel)
            await replayServer.markReady()
        }
        let replay = Task { try await replayServer.run(Transcript.session) }
        try await server.connect()
        let session = IMAPSessionB(server: server)

        let outcome = try await driveTranscriptSession(session)
        try await replay.value

        #expect(Set(["IDLE", "CONDSTORE", "QRESYNC"]).isSubset(of: outcome.capabilities))
        #expect(outcome.status == MailboxStatus(uidValidity: 1_700_000_000, uidNext: 4242, highestModSeq: 99_001, exists: 4242))
        #expect(outcome.messages.map(\.messageID) == Transcript.messageIDs)
        #expect(outcome.messages.map(\.uid) == [4239, 4240, 4241])
        #expect(outcome.messages.allSatisfy { $0.hasBodyStructure })
        #expect(outcome.idleEvents.contains(.exists(4243)))
        guard case .serverClosed = outcome.idleError else {
            Issue.record("IDLE should end with the server's BYE, got \(String(describing: outcome.idleError))")
            return
        }
        #expect(await replayServer.unscripted.isEmpty)
    }
}
