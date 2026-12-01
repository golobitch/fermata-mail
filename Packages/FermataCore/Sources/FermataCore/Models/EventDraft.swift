import Foundation

/// An event that does not exist yet: the payload of a queued `.upsertEvent` action,
/// and later of `CalendarBackend.upsert`.
public struct EventDraft: Codable, Sendable, Hashable {
    public var title: String
    public var start: Date
    public var end: Date
    public var isAllDay: Bool
    public var location: String?

    public init(title: String, start: Date, end: Date, isAllDay: Bool, location: String?) {
        self.title = title
        self.start = start
        self.end = end
        self.isAllDay = isAllDay
        self.location = location
    }
}
