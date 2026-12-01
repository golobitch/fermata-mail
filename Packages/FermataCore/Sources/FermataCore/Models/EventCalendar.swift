import Foundation

/// One calendar, including local ones (spec section 5, `calendar`). Named to avoid
/// `Foundation.Calendar`. Fermata-only when `accountID` is nil, hence `modifiedAt`.
public struct EventCalendar: Codable, Sendable, Hashable, Identifiable {
    public let id: UUID
    /// nil for a calendar stored only on this Mac.
    public var accountID: UUID?
    public var name: String
    public var colorHex: String
    public var isVisible: Bool
    public var isReadOnly: Bool
    public var providerID: String?
    public var modifiedAt: Date

    public init(
        id: UUID, accountID: UUID?, name: String, colorHex: String, isVisible: Bool,
        isReadOnly: Bool, providerID: String?, modifiedAt: Date
    ) {
        self.id = id
        self.accountID = accountID
        self.name = name
        self.colorHex = colorHex
        self.isVisible = isVisible
        self.isReadOnly = isReadOnly
        self.providerID = providerID
        self.modifiedAt = modifiedAt
    }
}
