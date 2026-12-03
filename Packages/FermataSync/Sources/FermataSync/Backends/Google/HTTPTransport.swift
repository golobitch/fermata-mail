import Foundation

/// The seam between the Google backend and the network. Tests answer through a stub.
public protocol HTTPTransport: Sendable {
    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse)
}

extension URLComponents {
    /// Sets the query from `items`, with each '+' written as `%2B`. `queryItems` leaves a '+'
    /// as it is, and Google reads a bare '+' as a space: in a search for a Gmail Message-ID, or
    /// in a `login_hint` (phase 3 final review C2). Every Google request builds its query here.
    mutating func setGoogleQuery(_ items: [URLQueryItem]) {
        queryItems = items.isEmpty ? nil : items
        percentEncodedQuery = percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
    }
}

public struct URLSessionTransport: HTTPTransport {
    let session: URLSession

    /// A private session with no disk cache or cookie storage: Bearer headers and mail responses
    /// must not land in Cache.db, outside the Keychain and the store.
    private static let privateSession: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.urlCache = nil
        configuration.httpCookieStorage = nil
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        return URLSession(configuration: configuration)
    }()

    public init() { session = Self.privateSession }

    public init(session: URLSession) { self.session = session }

    public func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw URLError(.badServerResponse) }
        return (data, http)
    }
}
