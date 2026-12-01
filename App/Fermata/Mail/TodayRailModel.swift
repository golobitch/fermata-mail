import FermataCore
import Foundation

/// The Today rail (Main.dc.html, aside): next event, today's agenda, dates found in mail.
struct TodayRailModel {
    struct NextUp: Equatable { let countdown: String; let title: String; let detail: String }
    struct AgendaItem: Equatable { let time: String; let title: String; let meta: String; let colorHex: String }
    struct FoundItem: Equatable, Identifiable { let id: Suggestion.ID; let title: String; let meta: String }

    let dateLabel: String
    let nextUp: NextUp?
    let agenda: [AgendaItem]
    let found: [FoundItem]

    init(model: AppModel) {
        let calendar = model.calendar
        let now = model.now
        dateLabel = AppFormat.format(now, "EEE d MMM", calendar)

        let visible = Dictionary(uniqueKeysWithValues: model.calendars.filter(\.isVisible).map { ($0.id, $0) })
        let today = model.events
            .filter { !$0.isAllDay && visible[$0.calendarID] != nil && calendar.isDate($0.start, inSameDayAs: now) }
            .sorted { $0.start < $1.start }

        if let next = today.first(where: { $0.start > now }) {
            let range = AppFormat.timeRange(next.start, next.end, calendar)
            nextUp = NextUp(
                countdown: "Next up in \(AppFormat.countdown(from: now, to: next.start))",
                title: next.title,
                detail: next.location.map { "\(range) · \($0)" } ?? range)
        } else {
            nextUp = nil
        }

        agenda = today.map { event in
            let eventCalendar = visible[event.calendarID]
            let owner = eventCalendar?.accountID.flatMap { model.account($0)?.displayName } ?? "On this Mac"
            let minutes = Int(event.end.timeIntervalSince(event.start) / 60)
            let lead = event.location ?? (minutes < 30 ? "\(minutes) min" : nil)
            return AgendaItem(
                time: AppFormat.time(event.start, calendar),
                title: event.title,
                meta: [lead, owner].compactMap { $0 }.joined(separator: " · "),
                colorHex: eventCalendar?.colorHex ?? "#5E5E63")
        }

        // Only the few messages suggestions came from, not every message.
        let sources = Set(model.suggestions.map(\.messageID))
        var senders: [Message.ID: String] = [:]
        for message in model.messages where sources.contains(message.id) {
            senders[message.id] = message.from.name ?? message.from.address
        }
        found = model.suggestions.filter { $0.state == .pending }.map { suggestion in
            let when = MessageListModel.chip(suggestion.start, allDay: suggestion.isAllDay, calendar)
            return FoundItem(id: suggestion.id, title: suggestion.title, meta: "\(when) · \(senders[suggestion.messageID] ?? "")")
        }
    }
}
