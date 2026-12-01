import Foundation

/// A person's address as it appears in a header: optional display name plus the address.
public struct EmailAddress: Codable, Sendable, Hashable {
    public var name: String?
    public var address: String

    public init(name: String?, address: String) {
        self.name = name
        self.address = address
    }
}
