import Foundation

/// Holds a Google account's access token in memory and refreshes it from the stored refresh token.
public actor GoogleTokens {
    private let client: GoogleOAuthClient
    private let refreshToken: @Sendable () throws -> String?
    private let now: @Sendable () -> Date
    private var cached: GoogleAccessToken?
    private var inFlight: Task<GoogleAccessToken, any Error>?

    public init(
        client: GoogleOAuthClient,
        refreshToken: @escaping @Sendable () throws -> String?,
        now: @escaping @Sendable () -> Date = Date.init
    ) {
        self.client = client
        self.refreshToken = refreshToken
        self.now = now
    }

    /// Refreshes when under 60 s remain; concurrent callers share one refresh.
    public func accessToken() async throws -> String {
        if let cached, cached.expiresAt.timeIntervalSince(now()) >= 60 { return cached.value }
        if let inFlight { return try await inFlight.value.value }

        let stored: String?
        do { stored = try refreshToken() } catch { throw BackendError.transient(underlying: error) }
        guard let stored, !stored.isEmpty else { throw BackendError.needsSignIn }

        let client = self.client
        let stamp = now()
        let task = Task { try await client.refresh(stored, now: stamp) }
        inFlight = task
        defer { inFlight = nil }
        let token = try await task.value
        cached = token
        return token.value
    }

    /// After a 401: the next call refreshes.
    public func invalidate() { cached = nil }
}
