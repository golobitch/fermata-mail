/// Waits between retries after a transient failure: 1, 2, 4 … seconds, at most five minutes.
struct Backoff {
    static let cap: Duration = .seconds(300)
    private var attempt = 0

    mutating func next() -> Duration {
        defer { attempt += 1 }
        return min(.seconds(1 << min(attempt, 9)), Self.cap)
    }

    mutating func reset() {
        attempt = 0
    }
}
