import Foundation

/// A date found in a message, not yet an event (spec section 5, `suggestion`).
public struct Suggestion: Codable, Sendable, Hashable, Identifiable {
    public enum State: String, Codable, Sendable, Hashable {
        case pending, added, dismissed
    }

    public let id: UUID
    public var messageID: UUID
    public var title: String
    public var start: Date
    public var end: Date?
    public var isAllDay: Bool
    public var state: State

    public init(id: UUID, messageID: UUID, title: String, start: Date, end: Date?, isAllDay: Bool, state: State) {
        self.id = id
        self.messageID = messageID
        self.title = title
        self.start = start
        self.end = end
        self.isAllDay = isAllDay
        self.state = state
    }
}
