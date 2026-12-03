import FermataCore
import FermataSync
import Foundation
import Synchronization
import Testing
@testable import FermataScreens

/// Task 3.5: adding a Google account, and signing one in again (RF3-2, RF3-3).
struct AddGoogleAccountModelTests {
    static let clientID = "test-client.apps.googleusercontent.com"
    static let address = "ana@example.test"
    static let refreshToken = "1//test-refresh"
    static let oldRefreshToken = "1//test-old-refresh"

    /// Google's sign-in page: records each authorisation URL and answers as the person did.
    nonisolated final class FakeSignInPage: Sendable {
        enum Answer: Sendable { case approve, deny, cancel }

        let urls = Mutex<[URL]>([])
        let answer: Answer

        init(_ answer: Answer = .approve) { self.answer = answer }

        var authorize: AddGoogleAccountModel.Authorize {
            { url, scheme in
                self.urls.withLock { $0.append(url) }
                let state = Self.query(url, "state") ?? ""
                switch self.answer {
                case .approve: return URL(string: "\(scheme):/oauth2redirect?code=test-code&state=\(state)")!
                case .deny: return URL(string: "\(scheme):/oauth2redirect?error=access_denied&state=\(state)")!
                case .cancel: throw GoogleSignInError.cancelled
                }
            }
        }

        /// The `login_hint` of each authorisation asked for.
        var loginHints: [String?] { urls.withLock { $0 }.map { Self.query($0, "login_hint") } }

        static func query(_ url: URL, _ name: String) -> String? {
            URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first { $0.name == name }?.value
        }
    }

    /// Records the accounts the engine asks a backend for, and gives none.
    nonisolated final class StartedAccounts: Sendable {
        let ids = Mutex<[Account.ID]>([])
        var backend: SyncController.Backends {
            { account in
                self.ids.withLock { $0.append(account.id) }
                return nil
            }
        }
    }

    func model(_ test: TestController, google: StubGoogle = StubGoogle(), page: FakeSignInPage = FakeSignInPage(),
               signingInAgain account: Account? = nil) -> AddGoogleAccountModel {
        AddGoogleAccountModel(controller: test.controller, client: GoogleOAuthClient(clientID: Self.clientID, transport: google),
                              signingInAgain: account, authorize: page.authorize)
    }

    /// A Google account whose stored sign-in Google refused.
    func addNeedingSignIn(_ test: TestController) async throws -> Account {
        let account = googleAccount(Self.address, status: .needsSignIn)
        try await test.controller.add(account, refreshToken: Self.oldRefreshToken)
        return account
    }

    @Test func addsTheAccountWithItsRefreshToken() async throws {
        let test = try TestController()
        let page = FakeSignInPage()
        let model = model(test, page: page)
        #expect(model.state == .ready && model.canSignIn)

        await model.signIn()

        #expect(model.state == .added(model.accountID))
        #expect(page.loginHints == [nil], "a new account names no one to Google")
        let account = try #require(try test.controller.store.accounts().first)
        #expect(account.id == model.accountID)
        #expect(account.provider == .google && account.serviceName == "Google Workspace" && account.displayName == "Example")
        #expect(account.address == Self.address)
        #expect(account.syncsMail && !account.syncsCalendar, "mail only in phase 3 (plan call 12)")
        #expect(!account.agentRead && !account.agentQueue)
        #expect(try test.keychain.get(account: account.id, kind: .refreshToken) == Self.refreshToken)
        for file in try test.databaseFiles() {
            #expect(file.range(of: Data(Self.refreshToken.utf8)) == nil, "the refresh token lives only in the Keychain")
        }
        try await test.controller.remove(account.id)
    }

    @Test func gmailAddressIsCalledGmail() async throws {
        let test = try TestController()
        let model = model(test, google: StubGoogle(address: "ana@gmail.com"))

        await model.signIn()

        let account = try #require(try test.controller.store.accounts().first)
        #expect(account.serviceName == "Gmail" && account.displayName == "Gmail")
        let googlemail = AddGoogleAccountModel.names(for: "ana@googlemail.com")
        #expect(googlemail.service == "Gmail" && googlemail.label == "Gmail")
        let workspace = AddGoogleAccountModel.names(for: "ana@interledger.org")
        #expect(workspace.service == "Google Workspace" && workspace.label == "Interledger")
        try await test.controller.remove(account.id)
    }

    /// RF3-2: Google lets the person untick permissions; a grant without them saves nothing.
    @Test func missingScopesSavesNothing() async throws {
        let test = try TestController()
        let model = model(test, google: StubGoogle(scope: "https://www.googleapis.com/auth/gmail.modify"))

        await model.signIn()

        #expect(model.state == .failed("Fermata needs every permission Google asked about. Sign in again and leave them all ticked."))
        #expect(try test.controller.store.accounts().isEmpty)
        #expect(try test.keychain.get(account: model.accountID, kind: .refreshToken) == nil)
    }

    /// RF3-3: signing an account in again as a different Google account changes nothing.
    @Test func signingInAgainAsSomeoneElseIsRefused() async throws {
        let test = try TestController()
        let account = try await addNeedingSignIn(test)
        let page = FakeSignInPage()
        let model = model(test, google: StubGoogle(address: "bo@example.test"), page: page, signingInAgain: account)

        await model.signIn()

        #expect(page.loginHints == [Self.address], "Google is told which account to offer")
        #expect(model.state == .failed("You signed in as bo@example.test. To sign this account in again, choose ana@example.test at Google."))
        #expect(try test.keychain.get(account: account.id, kind: .refreshToken) == Self.oldRefreshToken)
        #expect(try test.controller.store.accounts().map(\.syncStatus) == [.needsSignIn])
        try await test.controller.remove(account.id)
    }

    @Test func signingInAgainReplacesTheTokenAndSyncs() async throws {
        let started = StartedAccounts()
        let test = try TestController(backend: started.backend)
        let account = try await addNeedingSignIn(test)
        #expect(started.ids.withLock { $0 }.isEmpty, "an account that needs signing in doesn't sync")
        let model = model(test, google: StubGoogle(address: "Ana@Example.test"), signingInAgain: account)

        await model.signIn()

        #expect(model.state == .added(account.id))
        let accounts = try test.controller.store.accounts()
        #expect(accounts.map(\.id) == [account.id])
        #expect(accounts.first?.syncStatus == .ok)
        #expect(try test.keychain.get(account: account.id, kind: .refreshToken) == Self.refreshToken)
        #expect(started.ids.withLock { $0 } == [account.id], "the engine starts the account again")
        await test.controller.stop()
        try await test.controller.remove(account.id)
    }

    @Test func alreadyAddedIsRefused() async throws {
        let test = try TestController()
        let existing = googleAccount(Self.address)
        try await test.controller.add(existing, refreshToken: Self.oldRefreshToken)
        let model = model(test, google: StubGoogle(address: "ANA@example.test"))

        await model.signIn()

        #expect(model.state == .failed("This Google account is already added. To renew its sign-in, choose Sign in again."))
        #expect(try test.controller.store.accounts().map(\.id) == [existing.id])
        #expect(try test.keychain.get(account: existing.id, kind: .refreshToken) == Self.oldRefreshToken)
        #expect(try test.keychain.get(account: model.accountID, kind: .refreshToken) == nil)
        try await test.controller.remove(existing.id)
    }

    @Test func cancelReturnsToReady() async throws {
        let test = try TestController()
        let model = model(test, page: FakeSignInPage(.cancel))

        await model.signIn()

        #expect(model.state == .ready)
        #expect(try test.controller.store.accounts().isEmpty)
        #expect(try test.keychain.get(account: model.accountID, kind: .refreshToken) == nil)
    }

    @Test func noClientIDSaysSo() async throws {
        let test = try TestController()
        let page = FakeSignInPage()
        let model = AddGoogleAccountModel(controller: test.controller, client: nil, authorize: page.authorize)
        let notSetUp = AddGoogleAccountModel.State.failed("This copy of Fermata isn't set up for Google sign-in.")
        #expect(model.state == notSetUp)
        #expect(!model.canSignIn)

        await model.signIn()

        #expect(model.state == notSetUp)
        #expect(page.urls.withLock { $0 }.isEmpty, "Google's page never opens")
        #expect(try test.controller.store.accounts().isEmpty)
    }

    /// Failures the copy table has no line for take the nearest one (controller's ruling).
    @Test func otherFailuresSayWhatWentWrong() async throws {
        let denied = "Google didn't give Fermata access."
        let unreachable = "Couldn't reach Google. Check your connection and try again."
        let cases: [(google: StubGoogle, page: FakeSignInPage, message: String)] = [
            (StubGoogle(), FakeSignInPage(.deny), denied),
            (StubGoogle(tokenStatus: 400), FakeSignInPage(), denied),
            (StubGoogle(tokenStatus: 503), FakeSignInPage(), unreachable),
            (StubGoogle(offline: true), FakeSignInPage(), unreachable),
        ]
        for (google, page, message) in cases {
            let test = try TestController()
            let model = model(test, google: google, page: page)
            await model.signIn()
            #expect(model.state == .failed(message))
            #expect(try test.controller.store.accounts().isEmpty)
            #expect(try test.keychain.get(account: model.accountID, kind: .refreshToken) == nil)
        }
    }
}

/// Google's token and profile endpoints, answered inline with made-up values (ruling R2:
/// FermataSyncTests' stub isn't visible from here).
nonisolated struct StubGoogle: HTTPTransport {
    var address = "ana@example.test"
    var scope = GoogleOAuthClient.scopes.joined(separator: " ")
    /// 400 answers `invalid_grant`.
    var tokenStatus = 200
    var offline = false

    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        if offline { throw URLError(.notConnectedToInternet) }
        let url = request.url!
        let (status, body): (Int, String) =
            switch url.path() {
            case "/token" where tokenStatus == 400: (400, #"{"error":"invalid_grant"}"#)
            case "/token" where tokenStatus != 200: (tokenStatus, "{}")
            case "/token":
                (200, #"{"access_token":"ya29.test-access","expires_in":3599,"refresh_token":"1//test-refresh","scope":"\#(scope)","token_type":"Bearer"}"#)
            case "/gmail/v1/users/me/profile": (200, #"{"emailAddress":"\#(address)","historyId":"1"}"#)
            default: (404, "{}")
            }
        return (Data(body.utf8), HTTPURLResponse(url: url, statusCode: status, httpVersion: nil, headerFields: nil)!)
    }
}
