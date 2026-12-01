import Foundation
import Security

/// Reads the app-specific password the owner stored with
/// `security add-generic-password -s com.fermata-mail.imap-spike -a <address> -w`.
public enum SpikeKeychain {
    public static let service = "com.fermata-mail.imap-spike"

    public struct Missing: Error, CustomStringConvertible {
        public let status: OSStatus
        public var description: String { "no Keychain item for service \(SpikeKeychain.service) (status \(status))" }
    }

    public static func password(for address: String) throws -> String {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: address,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        var result: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        guard status == errSecSuccess, let data = result as? Data, let password = String(data: data, encoding: .utf8) else {
            throw Missing(status: status)
        }
        return password
    }
}
