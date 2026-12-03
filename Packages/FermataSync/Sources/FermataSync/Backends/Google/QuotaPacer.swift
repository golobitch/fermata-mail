import Foundation

/// Keeps one account's Gmail calls under Google's quota of 250 units per user per second (plan
/// call 6): at most 200 units start in any one second, measured on the injected clock.
actor QuotaPacer {
    static let unitsPerSecond = 200

    private let timeline: Timeline
    /// The calls of the last second: when each started and what it cost.
    private var spent: [(at: Duration, units: Int)] = []

    init(clock: any Clock<Duration>) {
        timeline = Timeline(clock)
    }

    /// Returns once `units` more fit in the last second, sleeping until the oldest call leaves
    /// it when they don't. A cancelled caller returns at once, and its call fails as cancelled.
    func spend(_ units: Int) async {
        while true {
            let now = timeline.now()
            spent.removeAll { now - $0.at >= .seconds(1) }
            if spent.isEmpty || spent.reduce(0, { $0 + $1.units }) + units <= Self.unitsPerSecond {
                spent.append((now, units))
                return
            }
            guard (try? await timeline.sleepUntil(spent[0].at + .seconds(1))) != nil else { return }
        }
    }
}

/// An injected clock read as time since it was handed in, so code holding `any Clock` can note a
/// moment and sleep until one.
struct Timeline: Sendable {
    /// Time since the clock was handed in.
    let now: @Sendable () -> Duration
    /// Sleeps until that much time has passed since the clock was handed in.
    let sleepUntil: @Sendable (Duration) async throws -> Void

    init<C: Clock<Duration>>(_ clock: C) {
        let start = clock.now
        now = { start.duration(to: clock.now) }
        sleepUntil = { try await clock.sleep(until: start.advanced(by: $0), tolerance: nil) }
    }
}
