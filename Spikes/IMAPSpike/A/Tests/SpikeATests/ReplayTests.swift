import NIOCore
import NIOEmbedded
import SpikeA
import SpikeReplay
import SpikeShared
import Testing

/// Task 1.3, step 2: candidate A replays the synthetic session without a socket.
@Suite(.timeLimit(.minutes(1)))
struct ReplayTests {
    @Test func replaysTheSession() async throws {
        let channel = NIOAsyncTestingChannel()
        try await channel.connect(to: SocketAddress(ipAddress: "127.0.0.1", port: 993))
        let server = ReplayServer(channel: channel)
        let session = try await IMAPSessionA.prepare(on: channel)
        await server.markReady()
        let replay = Task { try await server.run(Transcript.session) }
        try await session.waitForGreeting()

        let outcome = try await driveTranscriptSession(session)
        try await replay.value

        #expect(Transcript.bigBodyStructure.utf8.count > 12 * 1024)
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
        #expect(await server.unscripted.isEmpty)
    }

    /// After the live run: at 31 minutes neither candidate got an answer to DONE from iCloud.
    /// This shows A's own DONE path works, so that silence came from the server.
    @Test func idleEndsCleanlyWithDone() async throws {
        let channel = NIOAsyncTestingChannel()
        try await channel.connect(to: SocketAddress(ipAddress: "127.0.0.1", port: 993))
        let server = ReplayServer(channel: channel)
        let session = try await IMAPSessionA.prepare(on: channel)
        await server.markReady()
        let replay = Task { try await server.run(Transcript.idleThenDone) }
        try await session.waitForGreeting()

        let events = EventLog()
        try await session.idle(for: .seconds(1)) { event in Task { await events.add(event) } }
        try await replay.value
        #expect(await events.all.contains(.exists(4243)))
    }
}

actor EventLog {
    private(set) var all: [IdleEvent] = []
    func add(_ event: IdleEvent) { all.append(event) }
}
