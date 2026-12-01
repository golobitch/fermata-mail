import FermataCore
import Foundation
import Security

/// Account secrets in the Keychain, one generic-password item per account and kind (spec
/// section 3). Nothing here logs, prints or carries a secret in an error.
public struct Keychain: Sendable {
    public enum Kind: String, Sendable {
        case appPassword, refreshToken
    }

    /// Which keychain holds the items. The app, signed with a team, uses `.dataProtection`
    /// (the iPhone app will share it); unsigned processes such as package tests can only use
    /// the file-based keychain.
    public enum Store: Sendable {
        case dataProtection, fileBased
    }

    /// A Keychain call failed. Holds the status only, never the secret.
    public struct Failure: Error, Equatable, CustomStringConvertible {
        public let status: OSStatus
        public init(status: OSStatus) { self.status = status }
        public var description: String { "Keychain error \(status)" }
    }

    private let service: String
    private let store: Store

    public init(service: String = "com.fermata-mail.Fermata", store: Store) {
        self.service = service
        self.store = store
    }

    public func set(_ secret: String, account: Account.ID, kind: Kind) throws {
        let data = Data(secret.utf8)
        let update: [String: Any] = [kSecValueData as String: data]
        let status = SecItemUpdate(query(account, kind) as CFDictionary, update as CFDictionary)
        if status == errSecItemNotFound {
            var item = query(account, kind)
            item[kSecValueData as String] = data
            item[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
            let added = SecItemAdd(item as CFDictionary, nil)
            guard added == errSecSuccess else { throw Failure(status: added) }
        } else if status != errSecSuccess {
            throw Failure(status: status)
        }
    }

    public func get(account: Account.ID, kind: Kind) throws -> String? {
        var item = query(account, kind)
        item[kSecReturnData as String] = true
        item[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: CFTypeRef?
        let status = SecItemCopyMatching(item as CFDictionary, &result)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess, let data = result as? Data else { throw Failure(status: status) }
        return String(decoding: data, as: UTF8.self)
    }

    /// Removes the item; succeeds when there was none.
    public func delete(account: Account.ID, kind: Kind) throws {
        let status = SecItemDelete(query(account, kind) as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else { throw Failure(status: status) }
    }

    /// Service "<service>.<kind>", account the account's UUID; never synchronised to iCloud.
    private func query(_ account: Account.ID, _ kind: Kind) -> [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: "\(service).\(kind.rawValue)",
            kSecAttrAccount as String: account.uuidString,
            kSecAttrSynchronizable as String: false,
            kSecUseDataProtectionKeychain as String: store == .dataProtection,
        ]
    }
}
