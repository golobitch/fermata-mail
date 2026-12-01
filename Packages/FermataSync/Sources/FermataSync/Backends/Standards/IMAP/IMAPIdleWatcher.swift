import FermataCore
import Foundation
import Synchronization

/// New mail in the INBOX, heard through IDLE on a connection of its own (task 1.5). IDLE is
/// renewed every 25 minutes; a DONE unanswered after 30 s, a BYE or a dropped connection means
/// reconnecting with backoff. Changes are coalesced to at most one every 2 s. A refused sign-in
/// ends the stream: the sync pass reports it to the person.
final class IMAPIdleWatcher: Sendable {
    static let idleLength: Duration = .seconds(25 * 60)
    static let doneTimeout: Duration = .seconds(30)
    static let coalescing: Duration = .seconds(2)
    static let inbox = RemoteMailbox.ID(rawValue: "INBOX")

    private struct State {
        var stopped = false
        var session: IMAPSession?
        /// A change was yielded less than `coalescing` ago.
        var cooling = false
        /// A change arrived while cooling.
        var pending = false
    }

    private let server: IMAPServerSettings
    private let password: @Sendable () throws -> String
    private let connector: IMAPConnector
    private let clock: any Clock<Duration>
    private let state = Mutex(State())

    init(server: IMAPServerSettings, password: @escaping @Sendable () throws -> String, connector: IMAPConnector,
         clock: any Clock<Duration>) {
        self.server = server
        self.password = password
        self.connector = connector
        self.clock = clock
    }

    /// Starts watching; ending the stream's iteration stops the watcher and closes its connection.
    func start() -> AsyncStream<RemoteMailbox.ID> {
        let (stream, continuation) = AsyncStream.makeStream(of: RemoteMailbox.ID.self)
        let run = Task { await self.watch(continuation) }
        continuation.onTermination = { _ in
            run.cancel()
            self.stop()
        }
        return stream
    }

    private func watch(_ changes: AsyncStream<RemoteMailbox.ID>.Continuation) async {
        var backoff = Backoff()
        while !Task.isCancelled {
            var session: IMAPSession?
            do {
                session = try await connector.connect(to: server, clock: clock)
                guard let session, adopt(session) else { break }
                try await session.authenticatePlain(user: server.user, password: try password())
                guard try await session.select(Self.inbox.rawValue) != nil else {
                    throw IMAPSessionError.unexpected("INBOX has no UIDVALIDITY")
                }
                backoff.reset()
                while !Task.isCancelled {
                    try await session.idle(for: Self.idleLength, doneTimeout: Self.doneTimeout) { _ in
                        self.changed(changes)
                    }
                }
            } catch {
                await release(session)
                switch IMAPErrors.map(error) {
                case .needsSignIn:
                    changes.finish()
                    return
                case .rateLimited(let retryAfter):
                    try? await clock.sleep(for: retryAfter)
                default:
                    try? await clock.sleep(for: backoff.next())
                }
            }
        }
        await release(nil)
        changes.finish()
    }

    /// Records the session so stopping can close it; false once stopped.
    private func adopt(_ session: IMAPSession) -> Bool {
        state.withLock { state in
            guard !state.stopped else { return false }
            state.session = session
            return true
        }
    }

    private func release(_ session: IMAPSession?) async {
        let current = state.withLock { state in
            defer { state.session = nil }
            return state.session
        }
        await (current ?? session)?.close()
    }

    private func stop() {
        let session = state.withLock { state in
            state.stopped = true
            defer { state.session = nil }
            return state.session
        }
        guard let session else { return }
        Task { await session.close() }
    }

    /// Yields the INBOX at once, then at most once more per `coalescing` window.
    private func changed(_ changes: AsyncStream<RemoteMailbox.ID>.Continuation) {
        let yieldNow = state.withLock { state in
            if state.cooling {
                state.pending = true
                return false
            }
            state.cooling = true
            return true
        }
        guard yieldNow else { return }
        changes.yield(Self.inbox)
        let clock = self.clock
        Task {
            while true {
                try? await clock.sleep(for: Self.coalescing)
                let again = self.state.withLock { state in
                    guard state.pending else {
                        state.cooling = false
                        return false
                    }
                    state.pending = false
                    return true
                }
                guard again else { return }
                changes.yield(Self.inbox)
            }
        }
    }
}
