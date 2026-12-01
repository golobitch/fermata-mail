import FermataCore
import Foundation

/// One timed block in the grid: an event, an invitation awaiting a reply, or a date found in mail.
struct PlacedEvent: Identifiable, Equatable {
    enum Style: Equatable {
        case calendar(colorHex: String)
        case invite
        case suggestion
    }

    /// Event.ID, or Suggestion.ID for a suggestion.
    let id: UUID
    let title: String
    let timeLabel: String
    let style: Style
    let start: Date
    let end: Date
    let slot: OverlapSlot
}

struct DayColumn: Equatable {
    let date: Date
    let isToday: Bool
    let isWeekend: Bool
    let allDay: [AllDayItem]
    let events: [PlacedEvent]
    /// Minutes since midnight at 1 pt per minute; today only.
    let nowOffset: CGFloat?

    struct AllDayItem: Equatable { let title: String; let colorHex: String }
}

extension DayColumn {
    /// Titles of the all-day events, as the tests read them.
    var allDayTitles: [String] { allDay.map(\.title) }
}

/// Lays out the days of a range for the week and day views (Calendar.dc.html).
enum WeekLayout {
    static func columns(for range: DateInterval, model: AppModel) -> [DayColumn] {
        let calendar = model.calendar
        let visible = Dictionary(uniqueKeysWithValues: model.calendars.filter(\.isVisible).map { ($0.id, $0) })
        var columns: [DayColumn] = []
        var day = range.start
        while day < range.end {
            let next = calendar.date(byAdding: .day, value: 1, to: day)!
            let dayRange = DateInterval(start: day, end: next)

            let onDay = model.events.filter { visible[$0.calendarID] != nil && $0.start < next && $0.end > day }
            let allDay = onDay.filter(\.isAllDay).map {
                DayColumn.AllDayItem(title: $0.title, colorHex: visible[$0.calendarID]?.colorHex ?? "#5E5E63")
            }

            var blocks: [(id: UUID, title: String, label: String, style: PlacedEvent.Style, start: Date, end: Date)] = onDay
                .filter { !$0.isAllDay }
                .map { event in
                    let style: PlacedEvent.Style = event.myResponse == .needsAction
                        ? .invite : .calendar(colorHex: visible[event.calendarID]?.colorHex ?? "#5E5E63")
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
                PlacedEvent(id: $0.id, title: $0.title, timeLabel: $0.label, style: $0.style, start: $0.start, end: $0.end, slot: $1)
            }

            let isToday = calendar.isDate(day, inSameDayAs: model.now)
            columns.append(DayColumn(
                date: day,
                isToday: isToday,
                isWeekend: calendar.isDateInWeekend(day),
                allDay: allDay,
                events: events,
                nowOffset: isToday ? CGFloat(model.now.timeIntervalSince(day) / 60) : nil))
            day = next
        }
        return columns
    }
}
