import FermataCore
import Foundation
import Synchronization
import Testing
@testable import FermataSync

/// Task 1.5: new mail through IDLE on a second connection, on a clock the tests move.
@Suite(.timeLimit(.minutes(1)))
struct IMAPIdleWatcherTests {
    static let inbox = RemoteMailbox.ID(rawValue: "INBOX")
    static let idleLength: Duration = .seconds(25 * 60)

    /// Greeting, sign-in, SELECT INBOX, and IDLE accepted.
    static var idling: [ReplayStep] {
        [
            .server("* OK [CAPABILITY IMAP4rev1 SASL-IR AUTH=PLAIN] Replay ready\r\n"),
            .client("AUTHENTICATE PLAIN"),
            .server("<tag> OK Authenticated\r\n"),
        ] + IMAPScript.select(next: 4243, exists: 4242) + [.client("IDLE"), .server("+ idling\r\n")]
    }

    func watcher(_ connections: ReplayConnections, clock: ManualClock) -> IMAPIdleWatcher {
        IMAPIdleWatcher(
            server: .iCloud(address: "ana@icloud.test"), password: { IMAPScript.password },
            connector: connections.connector, clock: clock)
    }

    /// How many times connection `index` sent `command` (its last word: "IDLE", "DONE").
    func count(_ command: String, _ connections: ReplayConnections, _ index: Int = 0) async -> Int {
        let servers = connections.servers
        guard servers.indices.contains(index) else { return 0 }
        return await servers[index].clientLines.filter { $0.split(separator: " ").last?.uppercased() == command }.count
    }

    @Test func newMailYieldsInbox() async throws {
        let connections = ReplayConnections(Self.idling + [.server("* 4243 EXISTS\r\n"), .silence])
        let stream = watcher(connections, clock: ManualClock()).start()
        var changes = stream.makeAsyncIterator()
        #expect(await changes.next() == Self.inbox)
    }

    @Test func changesAreCoalescedToOneEveryTwoSeconds() async throws {
        let connections = ReplayConnections(Self.idling + [
            .server("* 4243 EXISTS\r\n"), .server("* 12 FETCH (UID 99 FLAGS (\\Seen))\r\n"), .server("* 3 EXPUNGE\r\n"), .silence,
        ])
        let clock = ManualClock()
        let stream = watcher(connections, clock: clock).start()
        let yields = Mutex(0)
        let reader = Task { for await _ in stream { yields.withLock { $0 += 1 } } }
        defer { reader.cancel() }

        #expect(try await eventually("the first change at once") { yields.withLock { $0 } == 1 })
        #expect(try await eventually("the rest wait out the window") { clock.hasSleeper(endingIn: .seconds(2)) })
        try await Task.sleep(for: .milliseconds(50))
        #expect(yields.withLock { $0 } == 1)

        clock.advance(by: .seconds(2))
        #expect(try await eventually("one more for the rest") { yields.withLock { $0 } == 2 })
        try await Task.sleep(for: .milliseconds(50))
        #expect(yields.withLock { $0 } == 2)
    }

    @Test func idleRestartsEvery25Minutes() async throws {
        let connections = ReplayConnections(Self.idling + [
            .client("DONE"), .server("<tag> OK IDLE terminated\r\n"), .client("IDLE"), .server("+ idling\r\n"), .silence,
        ])
        let clock = ManualClock()
        let stream = watcher(connections, clock: clock).start()

        #expect(try await eventually("IDLE for 25 minutes") { clock.hasSleeper(endingIn: Self.idleLength) })
        clock.advance(by: Self.idleLength)
        #expect(try await eventually("IDLE again") { await count("IDLE", connections) == 2 })
        #expect(await count("DONE", connections) == 1)
        #expect(connections.servers.count == 1, "on the same connection")
        withExtendedLifetime(stream) {}
    }

    /// iCloud goes quiet after about 30 minutes: DONE is never answered.
    @Test func unansweredDoneReconnects() async throws {
        let connections = ReplayConnections(Self.idling + [.client("DONE"), .silence], Self.idling + [.silence])
        let clock = ManualClock()
        let stream = watcher(connections, clock: clock).start()

        #expect(try await eventually("IDLE for 25 minutes") { clock.hasSleeper(endingIn: Self.idleLength) })
        clock.advance(by: Self.idleLength)
        #expect(try await eventually("DONE sent") { await count("DONE", connections) == 1 })
        #expect(try await eventually("30 s for an answer") { clock.hasSleeper(endingIn: .seconds(30)) })
        clock.advance(by: .seconds(30))
        #expect(try await eventually("backoff before reconnecting") { clock.hasSleeper(endingIn: .seconds(1)) })
        clock.advance(by: .seconds(1))
        #expect(try await eventually("idling on a new connection") { await count("IDLE", connections, 1) == 1 })
        withExtendedLifetime(stream) {}
    }

    @Test func byeDuringIdleReconnects() async throws {
        let connections = ReplayConnections(
            Self.idling + [.server("* BYE Server shutting down\r\n"), .close], Self.idling + [.silence])
        let clock = ManualClock()
        let stream = watcher(connections, clock: clock).start()

        #expect(try await eventually("backoff before reconnecting") { clock.hasSleeper(endingIn: .seconds(1)) })
        clock.advance(by: .seconds(1))
        #expect(try await eventually("idling on a new connection") { await count("IDLE", connections, 1) == 1 })
        withExtendedLifetime(stream) {}
    }

    /// The account needs signing in again; the sync pass reports that, so IDLE just stops.
    @Test func refusedSignInEndsTheChanges() async throws {
        let connections = ReplayConnections([
            .server("* OK [CAPABILITY IMAP4rev1 SASL-IR AUTH=PLAIN] Replay ready\r\n"),
            .client("AUTHENTICATE PLAIN"),
            .server("<tag> NO [AUTHENTICATIONFAILED] Authentication Failed\r\n"),
        ])
        let stream = watcher(connections, clock: ManualClock()).start()
        var changes = stream.makeAsyncIterator()
        #expect(await changes.next() == nil)
    }
}
