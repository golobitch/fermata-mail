import FermataCore
import Foundation
import Observation

/// The free-times block in Compose (Compose.dc.html): slots to offer, toggled on and off.
@Observable public final class FreeTimesModel {
    public struct Slot: Identifiable, Equatable {
        public let id: Int
        public let day: String
        public let time: String
        public var isOffered: Bool
    }

    public private(set) var slots: [Slot]
    let checkedCalendarCount: Int

    init(slots intervals: [DateInterval], preselected: [Int], checkedCalendarCount: Int, calendar: Calendar) {
        slots = intervals.enumerated().map { index, interval in
            Slot(
                id: index,
                day: AppFormat.shortDay(interval.start, calendar),
                time: AppFormat.timeRange(interval.start, interval.end, calendar),
                isOffered: preselected.contains(index))
        }
        self.checkedCalendarCount = checkedCalendarCount
    }

    public func toggle(_ id: Int) {
        guard let index = slots.firstIndex(where: { $0.id == id }) else { return }
        slots[index].isOffered.toggle()
    }

    /// "3 slots offered · checked against 5 calendars"
    public var summary: String {
        let count = slots.filter(\.isOffered).count
        return "\(count) \(count == 1 ? "slot" : "slots") offered · checked against \(checkedCalendarCount) calendars"
    }
}
