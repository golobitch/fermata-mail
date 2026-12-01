import FermataCore
import Foundation
import Testing

/// RF0-2: touching, nested, three-way and chained overlaps.
struct OverlapLayoutTests {
    /// An interval on one day, from "09:00" to "10:00".
    private func at(_ start: String, _ end: String) -> DateInterval {
        func minutes(_ text: String) -> Double {
            let parts = text.split(separator: ":").map { Double($0)! }
            return parts[0] * 3600 + parts[1] * 60
        }
        let day = Date(timeIntervalSinceReferenceDate: 0)
        return DateInterval(start: day.addingTimeInterval(minutes(start)), end: day.addingTimeInterval(minutes(end)))
    }

    private func slots(_ intervals: [DateInterval]) -> [OverlapSlot] {
        OverlapLayout.slots(for: intervals)
    }

    private func slot(_ column: Int, _ count: Int) -> OverlapSlot {
        OverlapSlot(column: column, columnCount: count)
    }

    @Test func emptyInput() {
        #expect(slots([]) == [])
    }

    @Test func singleInterval() {
        #expect(slots([at("09:00", "10:00")]) == [slot(0, 1)])
    }

    @Test func touchingIntervalsDoNotShare() {
        #expect(slots([at("09:00", "10:00"), at("10:00", "11:00")]) == [slot(0, 1), slot(0, 1)])
    }

    @Test func thursdayFromTheMock() {
        let thursday = [at("13:00", "13:45"), at("14:00", "15:00"), at("14:30", "15:00")]
        #expect(slots(thursday) == [slot(0, 1), slot(0, 2), slot(1, 2)])
    }

    @Test func nested() {
        #expect(slots([at("09:00", "12:00"), at("10:00", "11:00")]) == [slot(0, 2), slot(1, 2)])
    }

    @Test func threeWay() {
        let intervals = [at("09:00", "11:00"), at("09:30", "10:30"), at("10:00", "12:00")]
        #expect(slots(intervals) == [slot(0, 3), slot(1, 3), slot(2, 3)])
    }

    @Test func chainReusesAFreedColumn() {
        let intervals = [at("09:00", "10:00"), at("09:30", "10:30"), at("10:15", "11:00")]
        #expect(slots(intervals) == [slot(0, 2), slot(1, 2), slot(0, 2)])
    }

    @Test func inputOrderIsKept() {
        let intervals = [at("14:30", "15:00"), at("13:00", "13:45"), at("14:00", "15:00")]
        #expect(slots(intervals) == [slot(1, 2), slot(0, 1), slot(0, 2)])
    }
}
