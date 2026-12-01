import Foundation

/// Attachment metadata; the file is downloaded on first open (spec section 5, `attachment`).
public struct Attachment: Codable, Sendable, Hashable, Identifiable {
    public let id: UUID
    public var messageID: UUID
    public var filename: String
    public var mimeType: String
    public var byteCount: Int
    public var localPath: String?

    public init(id: UUID, messageID: UUID, filename: String, mimeType: String, byteCount: Int, localPath: String?) {
        self.id = id
        self.messageID = messageID
        self.filename = filename
        self.mimeType = mimeType
        self.byteCount = byteCount
        self.localPath = localPath
    }
}
