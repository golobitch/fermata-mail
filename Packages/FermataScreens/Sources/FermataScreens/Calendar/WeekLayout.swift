import FermataCore
import Foundation

/// One timed block in the grid: an event, an invitation awaiting a reply, or a date found in mail.
public struct PlacedEvent: Identifiable, Equatable {
    public enum Style: Equatable {
        case calendar(colorHex: String)
        case invite
        case suggestion
    }

    /// Event.ID, or Suggestion.ID for a suggestion.
    public let id: UUID
    public let title: String
    public let timeLabel: String
    public let style: Style
    let start: Date
    let end: Date
    public let slot: OverlapSlot
    /// Minutes from the top of the day column (1 pt per minute).
    public var startMinute: CGFloat = 0
    public var endMinute: CGFloat = 0
}

public struct DayColumn: Equatable {
    public let date: Date
    public let isToday: Bool
    public let isWeekend: Bool
    public let allDay: [AllDayItem]
    public let events: [PlacedEvent]
    /// Clock minutes since midnight at 1 pt per minute; today only.
    public let nowOffset: CGFloat?

    public struct AllDayItem: Equatable { public let title: String; public let colorHex: String }
}

extension DayColumn {
    /// Titles of the all-day events, as the tests read them.
    public var allDayTitles: [String] { allDay.map(\.title) }
}

/// Lays out the days of a range for the week and day views (Calendar.dc.html).
public enum WeekLayout {
    public static func columns(for range: DateInterval, model: AppModel) -> [DayColumn] {
        let calendar = model.calendar
        let visible = Dictionary(uniqueKeysWithValues: model.calendars.filter(\.isVisible).map { ($0.id, $0) })
        var columns: [DayColumn] = []
        var day = range.start
        while day < range.end {
            let next = calendar.date(byAdding: .day, value: 1, to: day)!
            let dayRange = DateInterval(start: day, end: next)

            let onDay = model.events.filter { visible[$0.calendarID] != nil && $0.start < next && $0.end > day }
            let allDay = onDay.filter(\.isAllDay).map {
                DayColumn.AllDayItem(title: $0.title, colorHex: visible[$0.calendarID]?.colorHex ?? AccountColours.unknown)
            }

            var blocks: [(id: UUID, title: String, label: String, style: PlacedEvent.Style, start: Date, end: Date)] = onDay
                .filter { !$0.isAllDay }
                .map { event in
                    let style: PlacedEvent.Style = event.myResponse == .needsAction
                        ? .invite : .calendar(colorHex: visible[event.calendarID]?.colorHex ?? AccountColours.unknown)
                    return (event.id, event.title, AppFormat.timeRange(event.start, event.end, calendar), style, event.start, event.end)
                }
            for suggestion in model.suggestions where suggestion.state == .pending && !suggestion.isAllDay && dayRange.contains(suggestion.start) {
                let end = suggestion.end ?? suggestion.start.addingTimeInterval(3600)
                let label = "\(AppFormat.timeRange(suggestion.start, end, calendar)) · suggested from mail"
                blocks.append((suggestion.id, suggestion.title, label, .suggestion, suggestion.start, end))
            }
            blocks.sort { $0.start != $1.start ? $0.start < $1.start : $0.end > $1.end }
            let slots = OverlapLayout.slots(for: blocks.map {
                DateInterval(start: max($0.start, day), end: max(min($0.end, next), max($0.start, day)))
            })
            let events = zip(blocks, slots).map {
                PlacedEvent(id: $0.id, title: $0.title, timeLabel: $0.label, style: $0.style, start: $0.start, end: $0.end, slot: $1,
                            startMinute: clockMinute($0.start, day: day, next: next, calendar),
                            endMinute: clockMinute($0.end, day: day, next: next, calendar))
            }

            let isToday = calendar.isDate(day, inSameDayAs: model.now)
            columns.append(DayColumn(
                date: day,
                isToday: isToday,
                isWeekend: calendar.isDateInWeekend(day),
                allDay: allDay,
                events: events,
                nowOffset: isToday ? clockMinute(model.now, day: day, next: next, calendar) : nil))
            day = next
        }
        return columns
    }

    /// Minutes since midnight by the clock, clamped to the day: 09:00 is 540 even on a
    /// 23- or 25-hour day, and times outside the day pin to its top (0) or bottom (1440).
    static func clockMinute(_ date: Date, day: Date, next: Date, _ calendar: Calendar) -> CGFloat {
        if date <= day { return 0 }
        if date >= next { return 24 * 60 }
        let time = calendar.dateComponents([.hour, .minute, .second], from: date)
        return CGFloat((time.hour ?? 0) * 60 + (time.minute ?? 0)) + CGFloat(time.second ?? 0) / 60
    }
}
