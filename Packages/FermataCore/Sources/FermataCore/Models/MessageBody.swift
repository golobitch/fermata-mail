import Foundation

/// A message's text, fetched lazily and kept for offline use (spec section 5, `message_body`).
public struct MessageBody: Codable, Sendable, Hashable, Identifiable {
    public let id: UUID
    public var messageID: UUID
    public var plainText: String?
    public var sanitizedHTML: String?

    public init(id: UUID, messageID: UUID, plainText: String?, sanitizedHTML: String?) {
        self.id = id
        self.messageID = messageID
        self.plainText = plainText
        self.sanitizedHTML = sanitizedHTML
    }
}
