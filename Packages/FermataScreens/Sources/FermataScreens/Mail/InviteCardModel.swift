import FermataCore
import Foundation

/// One block in the invite card's timeline: another event, the invitation, or free time.
public struct TimelineBlock: Equatable {
    public enum Kind: Equatable {
        case event(title: String, colorHex: String)
        case invite
        case free(label: String)
    }

    public let kind: Kind
    public let start: Date
    public let end: Date
    public let slot: OverlapSlot
}

/// The invite card in the reading pane, the centre of the product (spec section 6):
/// the invitation, the hours around it from every calendar, any clash, and the RSVP row.
public struct InviteCardModel {
    let eventID: Event.ID
    public let dateTitle: String
    public let timeAndPlace: String
    public let summary: String
    public let clash: String?
    public let proposeLabel: String?
    public let timelineTitle: String
    /// The hour before the invitation to the hour after.
    public let window: DateInterval
    public let timeline: [TimelineBlock]

    /// Points per hour in the timeline (172 pt for three hours in the mock).
    public static let pointsPerHour: CGFloat = 56

    /// nil unless an invitation came from this message.
    init?(messageID: Message.ID, model: AppModel) {
        guard let invite = model.events.first(where: { $0.sourceMessageID == messageID && $0.myResponse != nil }) else {
            return nil
        }
        let calendar = model.calendar
        eventID = invite.id
        dateTitle = AppFormat.longDay(invite.start, calendar)
        let range = AppFormat.timeRange(invite.start, invite.end, calendar)
        timeAndPlace = invite.location.map { "\(range) · \($0)" } ?? range

        let guests = model.attendees.filter { $0.eventID == invite.id && $0.role != .organiser }
        let accepted = guests.filter { $0.response == .accepted }.count
        let calendarName = model.eventCalendar(invite.calendarID)?.name ?? "default"
        summary = "\(guests.count) invited · \(accepted) accepted · goes to your \(calendarName) calendar"

        let note = model.screens.inviteNotes.first { $0.eventID == invite.id }
        clash = note?.clash
        proposeLabel = note.map { "Propose \(AppFormat.time($0.proposedStart, calendar))" }

        let hour = calendar.component(.hour, from: invite.start)
        let part = hour < 12 ? "morning" : hour < 18 ? "afternoon" : "evening"
        timelineTitle = "Your \(AppFormat.format(invite.start, "EEEE", calendar)) \(part)"
        window = DateInterval(start: invite.start.addingTimeInterval(-3600), end: invite.end.addingTimeInterval(3600))
        timeline = Self.timeline(around: invite, model: model)
    }

    /// Every timed event on a visible calendar overlapping the hour before to the hour after,
    /// the invitation itself, and each gap of 30 minutes or more as free time.
    private static func timeline(around invite: Event, model: AppModel) -> [TimelineBlock] {
        let window = DateInterval(start: invite.start.addingTimeInterval(-3600), end: invite.end.addingTimeInterval(3600))
        let visible = Set(model.calendars.filter(\.isVisible).map(\.id))
        let others = model.events.filter {
            $0.id != invite.id && !$0.isAllDay && visible.contains($0.calendarID)
                && $0.start < window.end && $0.end > window.start
        }
        var blocks: [(kind: TimelineBlock.Kind, start: Date, end: Date)] = others.map { event in
            (.event(title: event.title, colorHex: model.eventCalendar(event.calendarID)?.colorHex ?? AccountColours.unknown), event.start, event.end)
        }
        blocks.append((.invite, invite.start, invite.end))

        var cursor = window.start
        for busy in blocks.sorted(by: { $0.start < $1.start }) {
            if busy.start.timeIntervalSince(cursor) >= 30 * 60 {
                blocks.append((.free(label: "Free until \(AppFormat.time(busy.start, model.calendar))"), cursor, busy.start))
            }
            cursor = max(cursor, busy.end)
        }
        if window.end.timeIntervalSince(cursor) >= 30 * 60 {
            blocks.append((.free(label: "Free until \(AppFormat.time(window.end, model.calendar))"), cursor, window.end))
        }

        blocks.sort { $0.start != $1.start ? $0.start < $1.start : $0.end > $1.end }
        let slots = OverlapLayout.slots(for: blocks.map { DateInterval(start: max($0.start, window.start), end: min($0.end, window.end)) })
        return zip(blocks, slots).map { TimelineBlock(kind: $0.kind, start: $0.start, end: $0.end, slot: $1) }
    }
}
