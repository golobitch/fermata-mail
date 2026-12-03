import Foundation
import Synchronization
import Testing

@testable import FermataSync

/// Answers by method and path (the query is ignored) from `Fixtures/Gmail/`, and records each request.
final class StubTransport: HTTPTransport, Sendable {
    enum Reply: Sendable {
        case fixture(String, status: Int = 200)
        case inline(status: Int, body: String, headers: [String: String] = [:])
    }

    private struct State {
        var routes: [String: Reply]
        var requests: [URLRequest] = []
    }

    private let state: Mutex<State>

    /// `routes` are keyed "METHOD /path", for example `"POST /token"`.
    init(_ routes: [String: Reply] = [:]) { state = Mutex(State(routes: routes)) }

    /// Replaces a route, for one test's `invalid_grant` or 503.
    func route(_ key: String, to reply: Reply) { state.withLock { $0.routes[key] = reply } }

    var requests: [URLRequest] { state.withLock { $0.requests } }

    func requests(to key: String) -> [URLRequest] { requests.filter { Self.key(for: $0) == key } }

    /// The decoded form body of a request.
    static func form(_ request: URLRequest) -> [String: String] {
        var components = URLComponents()
        components.percentEncodedQuery = request.httpBody.flatMap { String(data: $0, encoding: .utf8) }
        return Dictionary(uniqueKeysWithValues: (components.queryItems ?? []).map { ($0.name, $0.value ?? "") })
    }

    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let key = Self.key(for: request)
        let reply = state.withLock { state -> Reply? in
            state.requests.append(request)
            return state.routes[key]
        }
        guard let reply else { throw URLError(.unsupportedURL) }
        let (status, data, headers) = try Self.resolve(reply)
        let response = HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: headers)!
        return (data, response)
    }

    private static func key(for request: URLRequest) -> String {
        "\(request.httpMethod ?? "GET") \(request.url?.path ?? "")"
    }

    private static func resolve(_ reply: Reply) throws -> (Int, Data, [String: String]) {
        switch reply {
        case .inline(let status, let body, let headers):
            return (status, Data(body.utf8), headers)
        case .fixture(let name, let status):
            let url = try fixtureURL(name)
            return (status, try Data(contentsOf: url), ["Content-Type": "application/json"])
        }
    }

    private static func fixtureURL(_ name: String) throws -> URL {
        try #require(Bundle.module.url(forResource: name, withExtension: "json", subdirectory: "Fixtures/Gmail"))
    }
}
