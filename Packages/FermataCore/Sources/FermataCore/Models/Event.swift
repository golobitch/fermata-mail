import Foundation

/// A calendar event (spec section 5, `event`). Links back to the message it came from.
public struct Event: Codable, Sendable, Hashable, Identifiable {
    public enum Status: String, Codable, Sendable, Hashable {
        case confirmed, tentative, cancelled
    }

    public let id: UUID
    public var calendarID: UUID
    public var title: String
    public var start: Date
    public var end: Date
    public var isAllDay: Bool
    public var location: String?
    /// RRULE text. Expanding it into instances is task 4.3.
    public var recurrenceRule: String?
    public var status: Status
    /// The user's reply; nil when the event is not an invitation.
    public var myResponse: InviteResponse?
    public var sourceMessageID: UUID?
    /// Fermata-only: never sent to the provider.
    public var privateNotes: String?
    public var providerID: String?
    public var modifiedAt: Date

    public init(
        id: UUID, calendarID: UUID, title: String, start: Date, end: Date, isAllDay: Bool,
        location: String? = nil, recurrenceRule: String? = nil, status: Status = .confirmed,
        myResponse: InviteResponse? = nil, sourceMessageID: UUID? = nil, privateNotes: String? = nil,
        providerID: String? = nil, modifiedAt: Date
    ) {
        self.id = id
        self.calendarID = calendarID
        self.title = title
        self.start = start
        self.end = end
        self.isAllDay = isAllDay
        self.location = location
        self.recurrenceRule = recurrenceRule
        self.status = status
        self.myResponse = myResponse
        self.sourceMessageID = sourceMessageID
        self.privateNotes = privateNotes
        self.providerID = providerID
        self.modifiedAt = modifiedAt
    }
}
