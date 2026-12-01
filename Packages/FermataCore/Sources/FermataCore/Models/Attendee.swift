import Foundation

/// A person invited to an event, with their response (spec section 5, `attendee`).
public struct Attendee: Codable, Sendable, Hashable, Identifiable {
    public enum Role: String, Codable, Sendable, Hashable {
        case organiser, required, optional
    }

    public let id: UUID
    public var eventID: UUID
    public var person: EmailAddress
    public var role: Role
    public var response: InviteResponse
    public var isMe: Bool

    public init(id: UUID, eventID: UUID, person: EmailAddress, role: Role, response: InviteResponse, isMe: Bool) {
        self.id = id
        self.eventID = eventID
        self.person = person
        self.role = role
        self.response = response
        self.isMe = isMe
    }
}
