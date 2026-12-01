import FermataCore
import FermataSync
import Foundation
import Security
import Testing

/// Task 1.2: secrets live only in the Keychain, one item per account and kind.
/// Package tests use the file-based keychain under a throwaway service name.
struct KeychainTests {
    private let keychain = Keychain(service: "com.fermata-mail.tests.\(UUID())", store: .fileBased)
    private let account = UUID()

    @Test func setThenGetReturnsTheSecret() throws {
        defer { try? keychain.delete(account: account, kind: .appPassword) }
        try keychain.set("abcd-efgh-ijkl-mnop", account: account, kind: .appPassword)
        #expect(try keychain.get(account: account, kind: .appPassword) == "abcd-efgh-ijkl-mnop")
    }

    @Test func setTwiceReplaces() throws {
        defer { try? keychain.delete(account: account, kind: .appPassword) }
        try keychain.set("first-secret", account: account, kind: .appPassword)
        try keychain.set("second-secret", account: account, kind: .appPassword)
        #expect(try keychain.get(account: account, kind: .appPassword) == "second-secret")
    }

    @Test func getMissingIsNil() throws {
        #expect(try keychain.get(account: account, kind: .refreshToken) == nil)
    }

    @Test func deleteMissingDoesNotThrow() throws {
        try keychain.delete(account: account, kind: .appPassword)
    }

    @Test func accountsAndKindsAreSeparate() throws {
        let other = UUID()
        defer {
            try? keychain.delete(account: account, kind: .appPassword)
            try? keychain.delete(account: account, kind: .refreshToken)
            try? keychain.delete(account: other, kind: .appPassword)
        }
        try keychain.set("password-a", account: account, kind: .appPassword)
        try keychain.set("token-a", account: account, kind: .refreshToken)
        try keychain.set("password-b", account: other, kind: .appPassword)
        #expect(try keychain.get(account: account, kind: .appPassword) == "password-a")
        #expect(try keychain.get(account: account, kind: .refreshToken) == "token-a")
        #expect(try keychain.get(account: other, kind: .appPassword) == "password-b")
        try keychain.delete(account: account, kind: .appPassword)
        #expect(try keychain.get(account: account, kind: .appPassword) == nil)
        #expect(try keychain.get(account: other, kind: .appPassword) == "password-b")
    }

    /// An unsigned test process has no access to the data-protection keychain, so `set` fails.
    /// What it throws must not carry the secret.
    @Test func failureDescriptionNeverContainsTheSecret() {
        let secret = "very-secret-value-\(UUID())"
        let dataProtection = Keychain(service: "com.fermata-mail.tests.\(UUID())", store: .dataProtection)
        do {
            try dataProtection.set(secret, account: account, kind: .appPassword)
            try? dataProtection.delete(account: account, kind: .appPassword)
            Issue.record("expected the data-protection keychain to refuse an unsigned process")
        } catch {
            #expect(error as? Keychain.Failure == Keychain.Failure(status: errSecMissingEntitlement))
            #expect(!String(describing: error).contains(secret))
            #expect(!String(reflecting: error).contains(secret))
        }
    }
}
