import FermataCore
import Foundation

/// The Today rail (Main.dc.html, aside): next event, today's agenda, dates found in mail.
public struct TodayRailModel {
    public struct NextUp: Equatable { public let countdown: String; public let title: String; public let detail: String }
    public struct AgendaItem: Equatable { public let time: String; public let title: String; public let meta: String; public let colorHex: String }
    public struct FoundItem: Equatable, Identifiable { public let id: Suggestion.ID; public let title: String; public let meta: String }

    public let dateLabel: String
    public let nextUp: NextUp?
    public let agenda: [AgendaItem]
    public let found: [FoundItem]

    public init(model: AppModel) {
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
                colorHex: eventCalendar?.colorHex ?? AccountColours.unknown)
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
