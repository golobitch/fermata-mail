import CryptoKit
import Foundation

public struct GoogleAuthorization: Sendable {
    public let url: URL
    let state: String
    let verifier: String
}

public struct GoogleAccessToken: Sendable, Equatable {
    public let value: String
    public let expiresAt: Date

    public init(value: String, expiresAt: Date) {
        self.value = value
        self.expiresAt = expiresAt
    }
}

public struct GoogleGrant: Sendable {
    public let refreshToken: String
    public let accessToken: GoogleAccessToken
}

public enum GoogleSignInError: Error, Equatable {
    case cancelled, denied, stateMismatch, missingScopes, noRefreshToken
}

/// A failed Google call. Carries the status and Google's error code only, never a token.
struct GoogleHTTPError: Error, CustomStringConvertible {
    var status: Int
    var code: String?
    var description: String { "Google answered \(status)" + (code.map { " (\($0))" } ?? "") }
}

/// Google's OAuth for an iOS-type public client: PKCE, no client secret.
public struct GoogleOAuthClient: Sendable {
    public static let scopes = [
        "https://www.googleapis.com/auth/gmail.modify",
        "https://www.googleapis.com/auth/gmail.send",
        "https://www.googleapis.com/auth/calendar.events",
    ]

    private static let authorizationEndpoint = "https://accounts.google.com/o/oauth2/v2/auth"
    private static let tokenEndpoint = URL(string: "https://oauth2.googleapis.com/token")!
    private static let profileEndpoint = URL(string: "https://gmail.googleapis.com/gmail/v1/users/me/profile")!

    private let clientID: String
    private let transport: any HTTPTransport

    public init(clientID: String, transport: any HTTPTransport = URLSessionTransport()) {
        self.clientID = clientID
        self.transport = transport
    }

    /// The reversed client ID, which Google registers as the app's URL scheme.
    public var callbackScheme: String {
        let suffix = ".apps.googleusercontent.com"
        let id = clientID.hasSuffix(suffix) ? String(clientID.dropLast(suffix.count)) : clientID
        return "com.googleusercontent.apps." + id
    }

    private var redirectURI: String { callbackScheme + ":/oauth2redirect" }

    public func authorization(loginHint: String?) -> GoogleAuthorization {
        var generator = SystemRandomNumberGenerator()
        let unreserved = Array("ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")
        let verifier = String((0..<64).map { _ in unreserved.randomElement(using: &generator)! })
        let state = String((0..<32).map { _ in unreserved.randomElement(using: &generator)! })
        let challenge = Data(SHA256.hash(data: Data(verifier.utf8))).base64URLEncoded

        var components = URLComponents(string: Self.authorizationEndpoint)!
        var items = [
            URLQueryItem(name: "client_id", value: clientID),
            URLQueryItem(name: "redirect_uri", value: redirectURI),
            URLQueryItem(name: "response_type", value: "code"),
            URLQueryItem(name: "scope", value: Self.scopes.joined(separator: " ")),
            URLQueryItem(name: "code_challenge", value: challenge),
            URLQueryItem(name: "code_challenge_method", value: "S256"),
            URLQueryItem(name: "state", value: state),
            URLQueryItem(name: "prompt", value: "consent"),
        ]
        if let loginHint { items.append(URLQueryItem(name: "login_hint", value: loginHint)) }
        components.setGoogleQuery(items)
        return GoogleAuthorization(url: components.url!, state: state, verifier: verifier)
    }

    public func exchange(callback: URL, for authorization: GoogleAuthorization) async throws -> GoogleGrant {
        let query = URLComponents(url: callback, resolvingAgainstBaseURL: false)?.queryItems ?? []
        func value(_ name: String) -> String? { query.first { $0.name == name }?.value }

        if value("error") != nil { throw GoogleSignInError.denied }
        guard value("state") == authorization.state else { throw GoogleSignInError.stateMismatch }
        guard let code = value("code") else { throw GoogleSignInError.denied }

        let response = try await tokenRequest([
            "code": code,
            "code_verifier": authorization.verifier,
            "redirect_uri": redirectURI,
            "grant_type": "authorization_code",
        ])
        let granted = Set((response.scope ?? "").split(separator: " ").map(String.init))
        guard Self.scopes.allSatisfy(granted.contains) else { throw GoogleSignInError.missingScopes }
        guard let refreshToken = response.refresh_token, !refreshToken.isEmpty else {
            throw GoogleSignInError.noRefreshToken
        }
        return GoogleGrant(refreshToken: refreshToken, accessToken: response.accessToken(now: Date()))
    }

    /// Throws `BackendError`: `needsSignIn` for `invalid_grant`, `transient` for 5xx and network failures.
    public func refresh(_ refreshToken: String) async throws -> GoogleAccessToken {
        try await refresh(refreshToken, now: Date())
    }

    /// Stamps the expiry on the caller's clock, so `GoogleTokens` reads and writes one clock.
    func refresh(_ refreshToken: String, now: Date) async throws -> GoogleAccessToken {
        let response = try await tokenRequest([
            "refresh_token": refreshToken,
            "grant_type": "refresh_token",
        ])
        return response.accessToken(now: now)
    }

    public func profileAddress(_ token: GoogleAccessToken) async throws -> String {
        var request = URLRequest(url: Self.profileEndpoint)
        request.setValue("Bearer \(token.value)", forHTTPHeaderField: "Authorization")
        let (data, http) = try await send(request)
        guard (200..<300).contains(http.statusCode) else { throw Self.error(for: http, data: data) }
        struct Profile: Decodable { var emailAddress: String }
        do { return try JSONDecoder().decode(Profile.self, from: data).emailAddress }
        catch { throw BackendError.permanent(underlying: GoogleHTTPError(status: http.statusCode, code: "bad_profile")) }
    }

    // MARK: Plumbing

    private struct TokenResponse: Decodable {
        var access_token: String
        var expires_in: Double
        var refresh_token: String?
        var scope: String?

        func accessToken(now: Date) -> GoogleAccessToken {
            GoogleAccessToken(value: access_token, expiresAt: now.addingTimeInterval(expires_in))
        }
    }

    private func tokenRequest(_ form: [String: String]) async throws -> TokenResponse {
        var request = URLRequest(url: Self.tokenEndpoint)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._~")
        let body = form.merging(["client_id": clientID]) { a, _ in a }
            .sorted { $0.key < $1.key }
            .map { "\($0.key)=\($0.value.addingPercentEncoding(withAllowedCharacters: allowed) ?? "")" }
            .joined(separator: "&")
        request.httpBody = Data(body.utf8)
        let (data, http) = try await send(request)
        guard (200..<300).contains(http.statusCode) else { throw Self.error(for: http, data: data) }
        do { return try JSONDecoder().decode(TokenResponse.self, from: data) }
        catch { throw BackendError.permanent(underlying: GoogleHTTPError(status: http.statusCode, code: "bad_token_response")) }
    }

    private func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        do { return try await transport.send(request) }
        catch is CancellationError { throw CancellationError() }
        catch { throw BackendError.transient(underlying: error) }
    }

    private static func error(for response: HTTPURLResponse, data: Data) -> BackendError {
        struct Body: Decodable { var error: String? }
        let code = (try? JSONDecoder().decode(Body.self, from: data))?.error
        let failure = GoogleHTTPError(status: response.statusCode, code: code)
        switch response.statusCode {
        case 400 where code == "invalid_grant", 401: return .needsSignIn
        case 429:
            let seconds = response.value(forHTTPHeaderField: "Retry-After").flatMap(Int.init) ?? 60
            return .rateLimited(retryAfter: .seconds(seconds))
        case 500...: return .transient(underlying: failure)
        default: return .permanent(underlying: failure)
        }
    }
}

extension Data {
    fileprivate var base64URLEncoded: String {
        base64EncodedString().replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
    }
}
