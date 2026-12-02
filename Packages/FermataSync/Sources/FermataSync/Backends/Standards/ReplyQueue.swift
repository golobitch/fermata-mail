import NIOConcurrencyHelpers

enum ReplyQueueError: Error {
    case concurrentRead
}

/// What a server sent, in order, for one reader at a time (IMAP responses, task 1.5; SMTP
/// lines, task 2.3). A read waits at most `timeout` on the session's clock; once the
/// connection ends, every read throws the error it ended with.
final class ReplyQueue<Element: Sendable>: Sendable {
    private struct State {
        var buffered: [Element] = []
        var ended: (any Error)?
        var waiter: CheckedContinuation<Element, any Error>?
        var timer: Task<Void, Never>?
        var waiterID = 0
    }

    private let state = NIOLockedValueBox(State())
    private let clock: any Clock<Duration>
    private let timeoutError: any Error & Sendable

    init(clock: any Clock<Duration>, timeout: any Error & Sendable) {
        self.clock = clock
        timeoutError = timeout
    }

    func push(_ element: Element) {
        let waiter = state.withLockedValue { state in
            guard state.waiter != nil else {
                state.buffered.append(element)
                return nil as CheckedContinuation<Element, any Error>?
            }
            return Self.takeWaiter(&state)
        }
        waiter?.resume(returning: element)
    }

    func end(_ error: any Error) {
        let waiter = state.withLockedValue { state in
            if state.ended == nil { state.ended = error }
            return Self.takeWaiter(&state)
        }
        waiter?.resume(throwing: error)
    }

    /// The waiting reader, with its timer stopped.
    private static func takeWaiter(_ state: inout State) -> CheckedContinuation<Element, any Error>? {
        state.timer?.cancel()
        state.timer = nil
        defer { state.waiter = nil }
        return state.waiter
    }

    func next(timeout: Duration) async throws -> Element {
        let clock = self.clock
        return try await withCheckedThrowingContinuation { continuation in
            let (immediate, id): (Result<Element, any Error>?, Int) = state.withLockedValue { state in
                if !state.buffered.isEmpty { return (.success(state.buffered.removeFirst()), 0) }
                if let ended = state.ended { return (.failure(ended), 0) }
                // One reader at a time (final review C1): a second is refused, never left hanging.
                if state.waiter != nil { return (.failure(ReplyQueueError.concurrentRead), 0) }
                state.waiterID += 1
                state.waiter = continuation
                return (nil, state.waiterID)
            }
            if let immediate {
                continuation.resume(with: immediate)
                return
            }
            let timer = Task { [weak self] in
                do { try await clock.sleep(for: timeout) } catch { return }
                self?.expire(id)
            }
            let stale = state.withLockedValue { state in
                guard state.waiterID == id, state.waiter != nil else { return true }
                state.timer = timer
                return false
            }
            if stale { timer.cancel() }
        }
    }

    private func expire(_ id: Int) {
        let waiter = state.withLockedValue { state in
            guard state.waiterID == id, state.waiter != nil else { return nil as CheckedContinuation<Element, any Error>? }
            return Self.takeWaiter(&state)
        }
        waiter?.resume(throwing: timeoutError)
    }
}
