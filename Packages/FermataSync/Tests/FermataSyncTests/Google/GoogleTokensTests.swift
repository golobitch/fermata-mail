import Foundation
import Synchronization
import Testing

@testable import FermataSync

@Suite struct GoogleTokensTests {
    final class Clock: Sendable {
        private let value: Mutex<Date>
        init(_ start: Date) { value = Mutex(start) }
        var now: Date { get { value.withLock { $0 } } set { value.withLock { $0 = newValue } } }
    }

    func caught(_ body: () async throws -> some Any) async -> (any Error)? {
        do { _ = try await body(); return nil } catch { return error }
    }

    func tokens(_ stub: StubTransport, refreshToken: String? = "1//test-refresh", clock: Clock? = nil) -> GoogleTokens {
        let client = GoogleOAuthClient(clientID: "123456-abc.apps.googleusercontent.com", transport: stub)
        return GoogleTokens(client: client, refreshToken: { refreshToken }, now: { clock?.now ?? Date(timeIntervalSince1970: 1_800_000_000) })
    }

    @Test func refreshesWhenExpiredAndReusesUntilThen() async throws {
        let stub = StubTransport(["POST /token": .fixture("token-refresh")])
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        let clock = Clock(start)
        let tokens = tokens(stub, clock: clock)
        #expect(try await tokens.accessToken() == "ya29.test-refreshed")
        clock.now = start.addingTimeInterval(3000)
        _ = try await tokens.accessToken()
        #expect(stub.requests(to: "POST /token").count == 1)
        let form = StubTransport.form(stub.requests[0])
        #expect(form["grant_type"] == "refresh_token")
        #expect(form["refresh_token"] == "1//test-refresh")
        #expect(form["client_secret"] == nil)
        clock.now = start.addingTimeInterval(3540)  // under 60 s left
        _ = try await tokens.accessToken()
        #expect(stub.requests(to: "POST /token").count == 2)
    }

    @Test func invalidateForcesARefresh() async throws {
        let stub = StubTransport(["POST /token": .fixture("token-refresh")])
        let tokens = tokens(stub)
        _ = try await tokens.accessToken()
        await tokens.invalidate()
        _ = try await tokens.accessToken()
        #expect(stub.requests(to: "POST /token").count == 2)
    }

    @Test func concurrentCallsShareOneRefresh() async throws {
        let stub = StubTransport(["POST /token": .fixture("token-refresh")])
        let tokens = tokens(stub)
        let values = try await withThrowingTaskGroup(of: String.self) { group in
            for _ in 0..<5 { group.addTask { try await tokens.accessToken() } }
            return try await group.reduce(into: []) { $0.append($1) }
        }
        #expect(Set(values) == ["ya29.test-refreshed"])
        #expect(stub.requests(to: "POST /token").count == 1)
    }

    /// RF-3
    @Test func invalidGrantIsNeedsSignIn() async {
        let stub = StubTransport(["POST /token": .inline(status: 400, body: #"{"error":"invalid_grant"}"#)])
        let tokens = tokens(stub)
        let error = await caught { try await tokens.accessToken() }
        guard case BackendError.needsSignIn? = error else { Issue.record("got \(String(describing: error))"); return }
    }

    @Test func noStoredRefreshTokenIsNeedsSignIn() async {
        let stub = StubTransport()
        let tokens = tokens(stub, refreshToken: nil)
        let error = await caught { try await tokens.accessToken() }
        guard case BackendError.needsSignIn? = error else { Issue.record("got \(String(describing: error))"); return }
        #expect(stub.requests.isEmpty)
    }

    @Test func serverErrorIsTransient() async {
        let stub = StubTransport(["POST /token": .inline(status: 503, body: "{}")])
        let tokens = tokens(stub)
        let error = await caught { try await tokens.accessToken() }
        guard case BackendError.transient(let inner)? = error else { Issue.record("got \(String(describing: error))"); return }
        #expect(!String(describing: inner).contains("test-refresh"))
    }

    @Test func defaultTransportKeepsNothingOnDisk() {
        let configuration = URLSessionTransport().session.configuration
        #expect(configuration.urlCache == nil)
        #expect(configuration.httpCookieStorage == nil)
        #expect(configuration.requestCachePolicy == .reloadIgnoringLocalCacheData)
    }
}
