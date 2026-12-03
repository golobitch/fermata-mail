import CryptoKit
import Foundation
import Testing

@testable import FermataSync

@Suite struct GoogleOAuthTests {
    static let clientID = "123456-abc.apps.googleusercontent.com"
    static let callbackBase = "com.googleusercontent.apps.123456-abc:/oauth2redirect"

    func client(_ stub: StubTransport = StubTransport()) -> GoogleOAuthClient {
        GoogleOAuthClient(clientID: Self.clientID, transport: stub)
    }

    func query(_ url: URL) -> [String: String] {
        let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        return Dictionary(uniqueKeysWithValues: items.map { ($0.name, $0.value ?? "") })
    }

    func callback(code: String? = "4/test-code", state: String, error: String? = nil) -> URL {
        var c = URLComponents(string: Self.callbackBase)!
        c.queryItems = [code.map { URLQueryItem(name: "code", value: $0) }, error.map { URLQueryItem(name: "error", value: $0) },
                        URLQueryItem(name: "state", value: state)].compactMap { $0 }
        return c.url!
    }

    @Test func authorizationURLCarriesPKCEAndScopes() throws {
        let oauth = client()
        let auth = oauth.authorization(loginHint: "ana@example.test")
        #expect(oauth.callbackScheme == "com.googleusercontent.apps.123456-abc")
        #expect(auth.url.host == "accounts.google.com")
        #expect(auth.url.path == "/o/oauth2/v2/auth")
        let q = query(auth.url)
        #expect(q["client_id"] == Self.clientID)
        #expect(q["redirect_uri"] == Self.callbackBase)
        #expect(q["response_type"] == "code")
        #expect(q["scope"] == GoogleOAuthClient.scopes.joined(separator: " "))
        #expect(q["code_challenge_method"] == "S256")
        #expect(q["prompt"] == "consent")
        #expect(q["login_hint"] == "ana@example.test")
        #expect(q["state"]?.isEmpty == false)
        #expect(auth.verifier.count == 64)
        let unreserved = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")
        #expect(auth.verifier.unicodeScalars.allSatisfy(unreserved.contains))
        let expected = Data(SHA256.hash(data: Data(auth.verifier.utf8))).base64EncodedString()
            .replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
        #expect(q["code_challenge"] == expected)
        #expect(client().authorization(loginHint: nil).url.absoluteString.contains("login_hint") == false)
    }

    /// Phase 3 final review C2: a '+' in the hint reaches Google as `%2B`, not as a space.
    @Test func plusInLoginHintIsEncoded() {
        let url = client().authorization(loginHint: "ana+work@example.test").url

        #expect(url.absoluteString.contains("login_hint=ana%2Bwork@example.test"), "\(url.absoluteString)")
        #expect(url.query?.contains("+") == false)
        #expect(query(url)["login_hint"] == "ana+work@example.test")
    }

    @Test func callbackWithWrongStateIsRefused() async {
        let oauth = client()
        let auth = oauth.authorization(loginHint: nil)
        await #expect(throws: GoogleSignInError.stateMismatch) {
            try await oauth.exchange(callback: callback(state: "other"), for: auth)
        }
    }

    @Test func callbackWithErrorAccessDeniedIsDenied() async {
        let oauth = client()
        let auth = oauth.authorization(loginHint: nil)
        await #expect(throws: GoogleSignInError.denied) {
            try await oauth.exchange(callback: callback(code: nil, state: auth.state, error: "access_denied"), for: auth)
        }
    }

    @Test func exchangeSendsVerifierAndNoSecret() async throws {
        let stub = StubTransport(["POST /token": .fixture("token-grant")])
        let oauth = client(stub)
        let auth = oauth.authorization(loginHint: nil)
        let grant = try await oauth.exchange(callback: callback(state: auth.state), for: auth)
        #expect(grant.refreshToken == "1//test-refresh")
        #expect(grant.accessToken.value == "ya29.test-access")
        let form = StubTransport.form(try #require(stub.requests.first))
        #expect(form["code"] == "4/test-code")
        #expect(form["code_verifier"] == auth.verifier)
        #expect(form["redirect_uri"] == Self.callbackBase)
        #expect(form["grant_type"] == "authorization_code")
        #expect(form["client_id"] == Self.clientID)
        #expect(form["client_secret"] == nil)
        #expect(stub.requests.first?.url?.absoluteString == "https://oauth2.googleapis.com/token")
    }

    /// RF3-2
    @Test func grantWithoutSendScopeIsRefused() async {
        let oauth = client(StubTransport(["POST /token": .fixture("token-grant-no-send")]))
        let auth = oauth.authorization(loginHint: nil)
        await #expect(throws: GoogleSignInError.missingScopes) {
            try await oauth.exchange(callback: callback(state: auth.state), for: auth)
        }
    }

    @Test func grantWithoutRefreshTokenIsRefused() async {
        let oauth = client(StubTransport(["POST /token": .fixture("token-grant-no-refresh")]))
        let auth = oauth.authorization(loginHint: nil)
        await #expect(throws: GoogleSignInError.noRefreshToken) {
            try await oauth.exchange(callback: callback(state: auth.state), for: auth)
        }
    }
}
