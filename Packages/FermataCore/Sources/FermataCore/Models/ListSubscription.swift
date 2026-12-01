import Foundation

/// One list sender and its unsubscribe state (spec section 5, `subscription`; section 7).
/// Named to avoid `Combine.Subscription`, which SwiftUI re-exports.
public struct ListSubscription: Codable, Sendable, Hashable, Identifiable {
    /// How a sweep can unsubscribe, per the spec's method table.
    public enum Method: String, Codable, Sendable, Hashable {
        case oneClick, byEmail, notAutomated, blockOnly
    }

    public enum Status: String, Codable, Sendable, Hashable {
        case active, watching, stillMailing, quiet, failed
    }

    public let id: UUID
    public var accountID: UUID
    public var name: String
    public var senderAddress: String
    public var listID: String?
    public var method: Method
    public var unsubscribeURI: String?
    public var mailCount30Days: Int
    public var openedCount30Days: Int
    public var status: Status
    public var requestedAt: Date?
    public var watchUntil: Date?
    public var modifiedAt: Date

    public init(
        id: UUID, accountID: UUID, name: String, senderAddress: String, listID: String?,
        method: Method, unsubscribeURI: String?, mailCount30Days: Int, openedCount30Days: Int,
        status: Status, requestedAt: Date?, watchUntil: Date?, modifiedAt: Date
    ) {
        self.id = id
        self.accountID = accountID
        self.name = name
        self.senderAddress = senderAddress
        self.listID = listID
        self.method = method
        self.unsubscribeURI = unsubscribeURI
        self.mailCount30Days = mailCount30Days
        self.openedCount30Days = openedCount30Days
        self.status = status
        self.requestedAt = requestedAt
        self.watchUntil = watchUntil
        self.modifiedAt = modifiedAt
    }
}
