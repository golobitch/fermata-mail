import Foundation
import Synchronization
import Testing

@testable import FermataSync

/// Answers from `Fixtures/Gmail/` by method, path and query, and records each request. A request
/// no route answers is a test issue.
final class StubTransport: HTTPTransport, Sendable {
    enum Reply: Sendable {
        case fixture(String, status: Int = 200, headers: [String: String] = [:])
        case inline(status: Int, body: String, headers: [String: String] = [:])
    }

    private struct State {
        var routes: [String: Reply]
        var requests: [URLRequest] = []
    }

    private let state: Mutex<State>

    /// `routes` are keyed "METHOD /path", for example `"POST /token"`, optionally with the query
    /// items a request must carry: `"GET /gmail/v1/users/me/messages?labelIds=INBOX"`. When
    /// several routes match, the one naming the most items answers.
    init(_ routes: [String: Reply] = [:]) { state = Mutex(State(routes: routes)) }

    /// Adds or replaces a route, for one test's `invalid_grant` or 503.
    func route(_ key: String, to reply: Reply) { state.withLock { $0.routes[key] = reply } }

    var requests: [URLRequest] { state.withLock { $0.requests } }

    /// The requests a route with this key would match.
    func requests(to key: String) -> [URLRequest] { requests.filter { Self.specificity(of: key, for: $0) != nil } }

    /// The decoded form body of a request.
    static func form(_ request: URLRequest) -> [String: String] {
        var components = URLComponents()
        components.percentEncodedQuery = request.httpBody.flatMap { String(data: $0, encoding: .utf8) }
        return Dictionary(uniqueKeysWithValues: (components.queryItems ?? []).map { ($0.name, $0.value ?? "") })
    }

    /// A request's query items, in order.
    static func query(_ request: URLRequest) -> [URLQueryItem] {
        request.url.flatMap { URLComponents(url: $0, resolvingAgainstBaseURL: false)?.queryItems } ?? []
    }

    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let reply = state.withLock { state -> Reply? in
            state.requests.append(request)
            return state.routes
                .compactMap { key, reply in Self.specificity(of: key, for: request).map { ($0, reply) } }
                .max { $0.0 < $1.0 }?.1
        }
        guard let reply else {
            Issue.record("unrouted \(request.httpMethod ?? "GET") \(request.url?.path ?? "")?\(request.url?.query ?? "")")
            throw URLError(.unsupportedURL)
        }
        let (status, data, headers) = try Self.resolve(reply)
        let response = HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: headers)!
        return (data, response)
    }

    /// How many query items the route names, or nil when it doesn't match the request.
    private static func specificity(of key: String, for request: URLRequest) -> Int? {
        let parts = key.split(separator: "?", maxSplits: 1)
        guard parts.first.map(String.init) == "\(request.httpMethod ?? "GET") \(request.url?.path ?? "")" else { return nil }
        var wanted = URLComponents()
        wanted.percentEncodedQuery = parts.count == 2 ? String(parts[1]) : nil
        let items = query(request)
        let required = wanted.queryItems ?? []
        return required.allSatisfy(items.contains) ? required.count : nil
    }

    private static func resolve(_ reply: Reply) throws -> (Int, Data, [String: String]) {
        switch reply {
        case .inline(let status, let body, let headers):
            return (status, Data(body.utf8), headers)
        case .fixture(let name, let status, let headers):
            let url = try fixtureURL(name)
            return (status, try Data(contentsOf: url), headers.merging(["Content-Type": "application/json"]) { mine, _ in mine })
        }
    }

    private static func fixtureURL(_ name: String) throws -> URL {
        try #require(Bundle.module.url(forResource: name, withExtension: "json", subdirectory: "Fixtures/Gmail"))
    }
}
