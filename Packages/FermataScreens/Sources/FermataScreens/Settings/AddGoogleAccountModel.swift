import FermataCore
import FermataSync
import Foundation
import Observation

/// The Add Google account sheet (task 3.5), also used to sign an account in again. Google's page
/// opens through `authorize`, which the app backs with a web authentication session.
@Observable public final class AddGoogleAccountModel: Identifiable {
    public enum State: Equatable {
        case ready, signingIn, failed(String), added(Account.ID)
    }

    /// Opens Google's page at `url` and returns the redirect to `callbackScheme`. Throws
    /// `GoogleSignInError.cancelled` when the person closes the page.
    public typealias Authorize = @Sendable (_ url: URL, _ callbackScheme: String) async throws -> URL

    public enum Copy {
        public static let title = "Add Google account"
        public static let signInAgainTitle = "Sign in to Google again"
        public static let signIn = "Sign in with Google…"
        public static let help = "Fermata asks Google for permission to read, organise and send your mail, and to manage your calendar events. Your sign-in is kept in this Mac's Keychain."
        static let denied = "Google didn't give Fermata access."
        static let missingScopes = "Fermata needs every permission Google asked about. Sign in again and leave them all ticked."
        static let alreadyAdded = "This Google account is already added. To renew its sign-in, choose Sign in again."
        static let unreachable = "Couldn't reach Google. Check your connection and try again."
        static let notSaved = "Couldn't save the sign-in in the Keychain. Try again."
        static let noClientID = "This copy of Fermata isn't set up for Google sign-in."

        static func wrongAccount(_ address: String, expected: String) -> String {
            "You signed in as \(address). To sign this account in again, choose \(expected) at Google."
        }
    }

    public private(set) var state: State
    /// The account being added (a new ID) or signed in again.
    let accountID: Account.ID
    /// Set when signing in again: Google is asked for this account, and only this one is taken.
    public let signingInAgain: Account?

    private let controller: SyncController
    private let client: GoogleOAuthClient?
    private let authorize: Authorize

    public var id: Account.ID { accountID }

    public init(controller: SyncController, client: GoogleOAuthClient?, signingInAgain account: Account? = nil,
                authorize: @escaping Authorize) {
        self.controller = controller
        self.client = client
        self.authorize = authorize
        signingInAgain = account
        accountID = account?.id ?? UUID()
        state = client == nil ? .failed(Copy.noClientID) : .ready
    }

    public var canSignIn: Bool {
        client != nil && state != .signingIn
    }

    /// Google's page, the code exchange, then the profile's address. Once the address checks out,
    /// the refresh token is saved, then the account, and it starts syncing. The first step that
    /// fails ends with its message; closing Google's page returns to `ready` with none.
    public func signIn() async {
        guard let client, canSignIn else { return }
        state = .signingIn
        let authorization = client.authorization(loginHint: signingInAgain?.address)
        let grant: GoogleGrant
        let address: String
        do {
            let callback = try await authorize(authorization.url, client.callbackScheme)
            grant = try await client.exchange(callback: callback, for: authorization)
            address = try await client.profileAddress(grant.accessToken)
        } catch GoogleSignInError.cancelled, is CancellationError {
            state = .ready
            return
        } catch {
            state = .failed(Self.message(for: error))
            return
        }
        let accounts = (try? controller.store.accounts()) ?? []
        if let account = signingInAgain {
            // RF3-3: another Google account can't take this one's place.
            guard Self.isSame(address, account.address) else {
                state = .failed(Copy.wrongAccount(address, expected: account.address))
                return
            }
        } else if accounts.contains(where: { Self.isSame($0.address, address) }) {
            state = .failed(Copy.alreadyAdded)
            return
        }
        do {
            if signingInAgain != nil {
                try await controller.signInAgain(accountID, refreshToken: grant.refreshToken)
            } else {
                try await controller.add(newAccount(address, among: accounts), refreshToken: grant.refreshToken)
            }
            state = .added(accountID)
        } catch {
            state = .failed(Copy.notSaved)
        }
    }

    /// The copy table's line for each failure, and for those it doesn't list the nearest one:
    /// Google refusing is "didn't give access", anything else "couldn't reach".
    static func message(for error: any Error) -> String {
        switch error {
        case GoogleSignInError.missingScopes: Copy.missingScopes
        case GoogleSignInError.denied, GoogleSignInError.stateMismatch, GoogleSignInError.noRefreshToken: Copy.denied
        case BackendError.needsSignIn, BackendError.permanent: Copy.denied
        default: Copy.unreachable
        }
    }

    private static func isSame(_ address: String, _ other: String) -> Bool {
        address.caseInsensitiveCompare(other) == .orderedSame
    }

    /// Plan call 12: Google's own domains are "Gmail"; any other is "Google Workspace", labelled
    /// with the first part of the domain, capitalised ("interledger.org" is "Interledger").
    static func names(for address: String) -> (service: String, label: String) {
        let domain = (address.split(separator: "@").last.map(String.init) ?? address).lowercased()
        if ["gmail.com", "googlemail.com"].contains(domain) { return ("Gmail", "Gmail") }
        let first = domain.split(separator: ".").first.map(String.init) ?? domain
        return ("Google Workspace", first.prefix(1).uppercased() + first.dropFirst())
    }

    /// Mail only in this phase (plan call 12); agent access off (spec section 8).
    private func newAccount(_ address: String, among accounts: [Account]) -> Account {
        let names = Self.names(for: address)
        return Account(
            id: accountID, provider: .google, serviceName: names.service, displayName: names.label, address: address,
            colorHex: AccountsSettingsModel.newAccountColour(among: accounts), syncsMail: true, syncsCalendar: false,
            agentRead: false, agentQueue: false)
    }
}
