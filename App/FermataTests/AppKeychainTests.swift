import FermataSync
import Foundation
import Testing

/// Task 1.2: the signed app reaches the data-protection keychain, the one the iPhone app will share.
/// Ad hoc signing ("Sign to Run Locally") cannot: the item calls fail with errSecMissingEntitlement.
struct AppKeychainTests {
    @Test func appUsesTheDataProtectionKeychain() throws {
        let keychain = Keychain(service: "com.fermata-mail.tests.\(UUID())", store: .dataProtection)
        let account = UUID()
        defer { try? keychain.delete(account: account, kind: .appPassword) }
        try keychain.set("abcd-efgh-ijkl-mnop", account: account, kind: .appPassword)
        #expect(try keychain.get(account: account, kind: .appPassword) == "abcd-efgh-ijkl-mnop")
        try keychain.delete(account: account, kind: .appPassword)
        #expect(try keychain.get(account: account, kind: .appPassword) == nil)
    }
}
