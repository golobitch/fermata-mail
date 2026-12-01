import FermataCore
import FermataSync
import Foundation
import Observation

/// The Add iCloud account sheet (task 1.9), also used to sign an account in again.
@Observable final class AddICloudAccountModel: Identifiable {
    enum State: Equatable {
        case editing, checking, failed(String), added(Account.ID)
    }

    typealias Verify = @Sendable (_ address: String, _ password: String) async throws -> Void

    enum Copy {
        static let title = "Add iCloud account"
        static let signInAgainTitle = "Sign in to iCloud again"
        static let addressField = "iCloud email address"
        static let passwordField = "App-specific password"
        static let help = "Use your main iCloud Mail address. iCloud needs an app-specific password for mail apps other than Apple's: make one at account.apple.com, under Sign-In and Security, App-Specific Passwords."
        static let openAccountPage = "Open account.apple.com"
        static let notAppSpecific = "This doesn't look like an app-specific password (four groups of four letters)."
        static let refused = "iCloud refused that password. Check that it is an app-specific password, not your Apple Account password."
        static let unreachable = "Couldn't reach iCloud. Check your connection and try again."
        static let alreadyAdded = "This iCloud account is already added. To use a new password, choose Sign in again."
        static let notSaved = "Couldn't save the password in the Keychain. Try again."
    }

    static let accountPage = URL(string: "https://account.apple.com")!

    var address: String
    var password = ""
    private(set) var state: State = .editing
    /// The account being added (a new ID) or signed in again.
    let accountID: Account.ID
    /// Set when signing in again: the address can't change.
    let signingInAgain: Account?

    private let controller: SyncController
    private let verify: Verify

    var id: Account.ID { accountID }

    init(controller: SyncController, signingInAgain account: Account? = nil,
         verify: @escaping Verify = { try await ICloudSignIn.verify(address: $0, password: $1) }) {
        self.controller = controller
        self.verify = verify
        signingInAgain = account
        accountID = account?.id ?? UUID()
        address = account?.address ?? ""
    }

    var canSubmit: Bool {
        state != .checking && trimmedAddress.contains("@") && !password.isEmpty
    }

    /// App-specific passwords are four groups of four letters, as Apple shows them.
    var passwordWarning: String? {
        let typed = password.trimmingCharacters(in: .whitespaces)
        guard !typed.isEmpty, typed.wholeMatch(of: /[A-Za-z]{4}(-?[A-Za-z]{4}){3}/) == nil else { return nil }
        return Copy.notAppSpecific
    }

    /// Checks the password with iCloud, then saves it to the Keychain, then saves the account
    /// and starts syncing it. The password field is emptied whatever happens.
    func submit() async {
        guard canSubmit else { return }
        let address = trimmedAddress
        let password = self.password.trimmingCharacters(in: .whitespaces)
        self.password = ""
        let accounts = (try? controller.store.accounts()) ?? []
        if signingInAgain == nil, accounts.contains(where: { $0.address.caseInsensitiveCompare(address) == .orderedSame }) {
            state = .failed(Copy.alreadyAdded)
            return
        }
        state = .checking
        do {
            try await verify(address, password)
        } catch BackendError.needsSignIn {
            state = .failed(Copy.refused)
            return
        } catch {
            state = .failed(Copy.unreachable)
            return
        }
        do {
            if signingInAgain != nil {
                try await controller.signInAgain(accountID, password: password)
            } else {
                try await controller.add(newAccount(address, among: accounts), password: password)
            }
            state = .added(accountID)
        } catch {
            state = .failed(Copy.notSaved)
        }
    }

    private var trimmedAddress: String {
        address.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Mail only until CalDAV arrives (phase 4); agent access off (spec section 8).
    private func newAccount(_ address: String, among accounts: [Account]) -> Account {
        let used = Set(accounts.map { $0.colorHex.uppercased() })
        let colour = Theme.accountPalette.first { !used.contains($0.uppercased()) } ?? Theme.accountPalette[accounts.count % Theme.accountPalette.count]
        return Account(
            id: accountID, provider: .iCloud, serviceName: "iCloud", displayName: "iCloud", address: address,
            colorHex: colour, syncsMail: true, syncsCalendar: false, agentRead: false, agentQueue: false)
    }
}
