import Foundation

/// A reply to an invitation. The UI calls `.tentative` "Maybe".
public enum InviteResponse: String, Codable, Sendable, Hashable {
    case accepted, tentative, declined, needsAction
}
