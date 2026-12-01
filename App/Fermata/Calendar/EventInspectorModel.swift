import FermataCore
import Foundation

/// The event inspector (Calendar.dc.html, aside): RSVP, people, source thread, private notes.
struct EventInspectorModel {
    struct Person: Equatable { let initials: String; let name: String; let status: String }
    struct ThreadCard: Equatable { let sender: String; let detail: String; let messageID: Message.ID }

    let eventID: Event.ID
    /// "Awaiting your reply" while an invitation has no answer.
    let statusPill: String?
    let title: String
    let when: String
    let place: String
    let showsRSVP: Bool
    let clash: String?
    let people: [Person]
    let thread: ThreadCard?

    init?(eventID: Event.ID, model: AppModel) {
        guard let event = model.events.first(where: { $0.id == eventID }) else { return nil }
        let calendar = model.calendar
        self.eventID = eventID
        title = event.title
        statusPill = event.myResponse == .needsAction ? "Awaiting your reply" : nil
        showsRSVP = event.myResponse != nil
        when = event.isAllDay
            ? AppFormat.longDay(event.start, calendar)
            : "\(AppFormat.longDay(event.start, calendar)), \(AppFormat.timeRange(event.start, event.end, calendar))"
        let calendarLabel = "\(model.eventCalendar(event.calendarID)?.name ?? "Default") calendar"
        place = event.location.map { "\($0) · \(calendarLabel)" } ?? calendarLabel
        clash = model.screens.inviteNotes.first { $0.eventID == eventID }?.clash

        let attendees = model.attendees.filter { $0.eventID == eventID }
        let ordered = attendees.filter { $0.role == .organiser }
            + attendees.filter { $0.role != .organiser && !$0.isMe }
            + attendees.filter { $0.role != .organiser && $0.isMe }
        people = ordered.map { attendee in
            let name = attendee.isMe ? "You" : attendee.person.name ?? attendee.person.address
            let status: String =
                switch (attendee.role, attendee.response) {
                case (.organiser, _): "Organiser"
                case (_, .accepted): "Accepted"
                case (_, .tentative): "Maybe"
                case (_, .declined): "Declined"
                case (_, .needsAction): "No reply"
                }
            return Person(initials: attendee.isMe ? "You" : ReadingPaneModel.initials(of: name), name: name, status: status)
        }

        if let source = event.sourceMessageID, let message = model.messages.first(where: { $0.id == source }) {
            let drafts = model.mailboxIDs(role: .drafts)
            let count = model.messages.filter { $0.threadID == message.threadID && drafts.isDisjoint(with: $0.mailboxIDs) }.count
            let time = AppFormat.time(message.date, calendar)
            let day: String
            if calendar.isDate(message.date, inSameDayAs: model.now) {
                day = "Today \(time)"
            } else if let yesterday = calendar.date(byAdding: .day, value: -1, to: model.now),
                calendar.isDate(message.date, inSameDayAs: yesterday)
            {
                day = "Yesterday \(time)"
            } else {
                day = "\(AppFormat.shortDay(message.date, calendar)) \(time)"
            }
            thread = ThreadCard(
                sender: message.from.name ?? message.from.address,
                detail: "\(day) · \(count == 1 ? "1 message" : "\(count) messages")",
                messageID: message.id)
        } else {
            thread = nil
        }
    }
}
