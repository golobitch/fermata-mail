import FermataCore
import FermataSync
import Foundation
import Synchronization
import Testing
@testable import FermataScreens

/// Task 1.9: adding an iCloud account with an app-specific password.
struct AddICloudAccountModelTests {
    static let address = "ana@icloud.test"
    static let password = "abcd-efgh-ijkl-mnop"

    /// Records each check and answers with `result`.
    final class FakeVerifier: Sendable {
        let calls = Mutex<[String]>([])
        let result: Result<Void, BackendError>

        init(_ result: Result<Void, BackendError> = .success(())) {
            self.result = result
        }

        var verify: AddICloudAccountModel.Verify {
            { address, _ in
                self.calls.withLock { $0.append(address) }
                try self.result.get()
            }
        }
    }

    func model(_ test: TestController, _ verifier: FakeVerifier = FakeVerifier()) -> AddICloudAccountModel {
        AddICloudAccountModel(controller: test.controller, verify: verifier.verify)
    }

    @Test func submitNeedsBothFields() async throws {
        let test = try TestController()
        let verifier = FakeVerifier()
        let model = model(test, verifier)
        #expect(!model.canSubmit)
        model.address = "ana"
        model.password = Self.password
        #expect(!model.canSubmit, "an address needs an @")
        model.address = Self.address
        model.password = ""
        #expect(!model.canSubmit)
        await model.submit()
        #expect(verifier.calls.withLock { $0 }.isEmpty)
        #expect(model.state == .editing)
        model.password = Self.password
        #expect(model.canSubmit)
    }

    @Test func nonAppSpecificPasswordWarns() throws {
        let model = model(try TestController())
        #expect(model.passwordWarning == nil)
        model.password = "hunter2"
        #expect(model.passwordWarning == "This doesn't look like an app-specific password (four groups of four letters).")
        for shaped in ["abcd-efgh-ijkl-mnop", "ABCD-EFGH-IJKL-MNOP", "abcdefghijklmnop", " abcd-efgh-ijkl-mnop "] {
            model.password = shaped
            #expect(model.passwordWarning == nil, "\(shaped)")
        }
    }

    @Test func refusedSignInShowsTheRefusalAndStoresNothing() async throws {
        let test = try TestController()
        let model = model(test, FakeVerifier(.failure(.needsSignIn)))
        model.address = Self.address
        model.password = "my-apple-account-password"

        await model.submit()

        #expect(model.state == .failed("iCloud refused that password. Check that it is an app-specific password, not your Apple Account password."))
        #expect(try test.controller.store.accounts().isEmpty)
        #expect(try test.keychain.get(account: model.accountID, kind: .appPassword) == nil)
    }

    @Test func unreachableICloudSaysSo() async throws {
        let model = model(try TestController(), FakeVerifier(.failure(.transient(underlying: URLError(.notConnectedToInternet)))))
        model.address = Self.address
        model.password = Self.password
        await model.submit()
        #expect(model.state == .failed("Couldn't reach iCloud. Check your connection and try again."))
    }

    @Test func successfulSignInStoresTheSecretAndTheAccount() async throws {
        let test = try TestController()
        let verifier = FakeVerifier()
        let model = model(test, verifier)
        model.address = " \(Self.address) "
        model.password = Self.password

        await model.submit()

        #expect(model.state == .added(model.accountID))
        #expect(verifier.calls.withLock { $0 } == [Self.address])
        let account = try #require(try test.controller.store.accounts().first)
        #expect(account.id == model.accountID)
        #expect(account.provider == .iCloud && account.serviceName == "iCloud" && account.address == Self.address)
        #expect(account.syncsMail)
        #expect(!account.agentRead && !account.agentQueue)
        #expect(try test.keychain.get(account: account.id, kind: .appPassword) == Self.password)
        try await test.controller.remove(account.id)
    }

    @Test func newAccountTakesTheFirstUnusedColour() async throws {
        let test = try TestController()
        try await test.controller.add(iCloudAccount("one@icloud.test", colour: "#3B6FE0"), password: Self.password)
        try await test.controller.add(iCloudAccount("two@icloud.test", colour: "#5B2A86"), password: Self.password)
        let model = model(test)
        model.address = Self.address
        model.password = Self.password
        await model.submit()
        let added = try #require(try test.controller.store.accounts().first { $0.id == model.accountID })
        #expect(added.colorHex == "#F09A1A")
        for account in try test.controller.store.accounts() { try await test.controller.remove(account.id) }
    }

    @Test func anAddressAlreadyAddedIsRefused() async throws {
        let test = try TestController()
        let existing = iCloudAccount(Self.address)
        try await test.controller.add(existing, password: Self.password)
        let verifier = FakeVerifier()
        let model = model(test, verifier)
        model.address = "ANA@icloud.test"
        model.password = Self.password

        await model.submit()

        #expect(model.state == .failed("This iCloud account is already added. To use a new password, choose Sign in again."))
        #expect(verifier.calls.withLock { $0 }.isEmpty)
        #expect(try test.controller.store.accounts().count == 1)
        try await test.controller.remove(existing.id)
    }

    @Test func passwordIsClearedAfterSubmit() async throws {
        let test = try TestController()
        for result: Result<Void, BackendError> in [.failure(.needsSignIn), .success(())] {
            let model = model(test, FakeVerifier(result))
            model.address = Self.address
            model.password = Self.password
            await model.submit()
            #expect(model.password.isEmpty)
        }
        for account in try test.controller.store.accounts() { try await test.controller.remove(account.id) }
    }

    @Test func signingInAgainKeepsTheAccountAndStoresTheNewPassword() async throws {
        let test = try TestController()
        var account = iCloudAccount(Self.address)
        account.syncStatus = .needsSignIn
        try await test.controller.add(account, password: "old0-pass-word-xxxx")
        let model = AddICloudAccountModel(controller: test.controller, signingInAgain: account, verify: FakeVerifier().verify)
        #expect(model.address == Self.address)
        model.password = Self.password

        await model.submit()

        #expect(model.state == .added(account.id))
        #expect(try test.controller.store.accounts().map(\.id) == [account.id])
        #expect(try test.controller.store.accounts().first?.syncStatus == .ok)
        #expect(try test.keychain.get(account: account.id, kind: .appPassword) == Self.password)
        try await test.controller.remove(account.id)
    }
}
