import Foundation

/// Attachment metadata; the file is downloaded on first open (spec section 5, `attachment`).
public struct Attachment: Codable, Sendable, Hashable, Identifiable {
    public let id: UUID
    public var messageID: UUID
    public var filename: String
    public var mimeType: String
    public var byteCount: Int
    public var localPath: String?
    /// Where the provider keeps it, opaque to the store: the IMAP section path for now, Gmail's
    /// attachment ID in phase 3 (task 2.8).
    public var partRef: String?

    public init(id: UUID, messageID: UUID, filename: String, mimeType: String, byteCount: Int, localPath: String?, partRef: String? = nil) {
        self.id = id
        self.messageID = messageID
        self.filename = filename
        self.mimeType = mimeType
        self.byteCount = byteCount
        self.localPath = localPath
        self.partRef = partRef
    }
}
