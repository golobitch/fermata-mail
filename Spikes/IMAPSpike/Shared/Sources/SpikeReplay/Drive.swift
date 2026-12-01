import Foundation
import SpikeShared
import Synchronization

/// What a candidate made of the transcript, for the tests to check.
public struct ReplayOutcome: Sendable {
    public var capabilities: [String]
    public var status: MailboxStatus
    public var messages: [FetchedMessage]
    public var idleEvents: [IdleEvent]
    public var idleError: SpikeError?
}

/// Drives a session through `Transcript.session` from the client side.
public func driveTranscriptSession(_ session: any SpikeSession) async throws -> ReplayOutcome {
    let capabilities = try await session.capabilities()
    try await session.authenticatePlain(user: "replay@example.test", password: "not-a-real-password")
    let status = try await session.select("INBOX")
    let messages = try await session.fetchHeaders(sequence: (Transcript.exists - 2)...Transcript.exists)
    let events = Mutex<[IdleEvent]>([])
    var idleError: SpikeError?
    do {
        try await session.idle(for: .seconds(20)) { event in events.withLock { $0.append(event) } }
    } catch let error as SpikeError {
        idleError = error
    } catch {
        idleError = .unexpected(String(describing: error))
    }
    return ReplayOutcome(
        capabilities: capabilities, status: status, messages: messages,
        idleEvents: events.withLock { $0 }, idleError: idleError)
}
