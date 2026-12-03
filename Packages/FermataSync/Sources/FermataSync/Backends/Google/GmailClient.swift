import Foundation

/// A Gmail answer the caller decides about (task 3.3a), beside `BackendError`.
public enum GmailError: Error, Equatable {
    /// A 404 for something other than history: the message or label is gone.
    case notFound
    /// Over the API's size limit; `OutboxRunner` gives the reason (task 3.4).
    case tooLarge
}

/// The calls the Gmail backend makes on `https://gmail.googleapis.com/gmail/v1/users/me/`
/// (task 3.3a). Each one is paced (plan call 6), carries the account's access token, and turns
/// a failure into a `BackendError`, or a `GmailError` where the caller decides.
struct GmailClient: Sendable {
    static let base = URL(string: "https://gmail.googleapis.com/gmail/v1/users/me/")!
    static let pageSize = 500
    /// What `HeaderParser` reads, asked for with `format=metadata`.
    static let metadataHeaders = [
        "From", "To", "Cc", "Reply-To", "Subject", "Date", "Message-ID", "In-Reply-To", "References",
        "List-Unsubscribe", "List-Unsubscribe-Post", "List-Id", "Authentication-Results",
    ]

    /// Quota units per call: Google's published costs (plan call 6).
    enum Cost {
        static let profile = 1
        static let labelsList = 1
        static let messagesList = 5
        static let messagesGet = 5
        static let historyList = 2
    }

    let tokens: GoogleTokens
    let transport: any HTTPTransport
    let pacer: QuotaPacer

    func profile() async throws -> GmailProfile {
        try await get("profile", cost: Cost.profile)
    }

    func labels() async throws -> [GmailLabel] {
        let list: GmailLabelList = try await get("labels", cost: Cost.labelsList)
        return list.labels ?? []
    }

    /// One page of the label's messages. With no label, every message outside Spam and Trash;
    /// Spam and Trash list their own.
    func messages(labelID: String?, pageToken: String?) async throws -> GmailMessageList {
        var query = [URLQueryItem(name: "maxResults", value: String(Self.pageSize))]
        switch labelID {
        case nil:
            query.append(URLQueryItem(name: "includeSpamTrash", value: "false"))
        case "SPAM", "TRASH":
            query += [URLQueryItem(name: "labelIds", value: labelID), URLQueryItem(name: "includeSpamTrash", value: "true")]
        default:
            query.append(URLQueryItem(name: "labelIds", value: labelID))
        }
        if let pageToken { query.append(URLQueryItem(name: "pageToken", value: pageToken)) }
        return try await get("messages", query: query, cost: Cost.messagesList, paged: pageToken != nil)
    }

    func metadata(of id: String) async throws -> GmailMessage {
        let query = [URLQueryItem(name: "format", value: "metadata")]
            + Self.metadataHeaders.map { URLQueryItem(name: "metadataHeaders", value: $0) }
        return try await get("messages/\(id)", query: query, cost: Cost.messagesGet)
    }

    /// Just `sizeEstimate`, to choose between `raw` and `full` (plan call 7).
    func size(of id: String) async throws -> Int {
        let message: GmailMessage = try await get("messages/\(id)", query: [URLQueryItem(name: "format", value: "minimal")], cost: Cost.messagesGet)
        return message.sizeEstimate ?? 0
    }

    /// The whole message as RFC 822 bytes.
    func raw(of id: String) async throws -> Data {
        let message: GmailMessage = try await get("messages/\(id)", query: [URLQueryItem(name: "format", value: "raw")], cost: Cost.messagesGet)
        guard let raw = message.raw, let bytes = Base64URL.decode(raw) else {
            throw BackendError.permanent(underlying: GoogleHTTPError(status: 200, code: "bad_response"))
        }
        return bytes
    }

    /// The part tree, with each small part's data and the others' attachment IDs.
    func full(of id: String) async throws -> GmailMessage {
        try await get("messages/\(id)", query: [URLQueryItem(name: "format", value: "full")], cost: Cost.messagesGet)
    }

    func attachment(_ attachmentID: String, of id: String) async throws -> Data {
        let body: GmailAttachmentBody = try await get("messages/\(id)/attachments/\(attachmentID)", cost: Cost.messagesGet)
        guard let data = body.data.flatMap(Base64URL.decode) else {
            throw BackendError.permanent(underlying: GoogleHTTPError(status: 200, code: "bad_response"))
        }
        return data
    }

    /// One page of changes since `start`. A start Gmail no longer keeps is `cursorInvalid` (RF-2).
    func history(since start: String, pageToken: String?) async throws -> GmailHistoryPage {
        var query = [URLQueryItem(name: "startHistoryId", value: start)]
        if let pageToken { query.append(URLQueryItem(name: "pageToken", value: pageToken)) }
        return try await get("history", query: query, cost: Cost.historyList, paged: pageToken != nil, isHistory: true)
    }

    // MARK: Plumbing

    /// A 401 drops the access token and tries once more with a fresh one.
    private func get<T: Decodable>(
        _ path: String, query: [URLQueryItem] = [], cost: Int, paged: Bool = false, isHistory: Bool = false
    ) async throws -> T {
        var components = URLComponents(url: Self.base.appending(path: path), resolvingAgainstBaseURL: false)!
        components.queryItems = query.isEmpty ? nil : query
        let url = components.url!
        var (data, response) = try await send(url, cost: cost)
        if response.statusCode == 401 {
            await tokens.invalidate()
            (data, response) = try await send(url, cost: cost)
        }
        guard (200..<300).contains(response.statusCode) else {
            throw Self.error(for: response, data: data, paged: paged, isHistory: isHistory)
        }
        do { return try JSONDecoder().decode(T.self, from: data) }
        catch { throw BackendError.permanent(underlying: GoogleHTTPError(status: response.statusCode, code: "bad_response")) }
    }

    private func send(_ url: URL, cost: Int) async throws -> (Data, HTTPURLResponse) {
        await pacer.spend(cost)
        let token = try await tokens.accessToken()
        var request = URLRequest(url: url)
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        do { return try await transport.send(request) }
        catch is CancellationError { throw CancellationError() }
        catch { throw BackendError.transient(underlying: error) }
    }

    /// The error table of task 3.3a. The underlying error carries the status and Google's
    /// reason only, never a token.
    static func error(for response: HTTPURLResponse, data: Data, paged: Bool, isHistory: Bool) -> any Error {
        let reason = (try? JSONDecoder().decode(GmailErrorBody.self, from: data))?.reason
        switch response.statusCode {
        case 401:
            return BackendError.needsSignIn
        case 403 where reason == "insufficientPermissions":
            return BackendError.needsSignIn
        case 403 where reason == "rateLimitExceeded" || reason == "userRateLimitExceeded", 429:
            let seconds = response.value(forHTTPHeaderField: "Retry-After").flatMap { Int($0.trimmingCharacters(in: .whitespaces)) }
            return BackendError.rateLimited(retryAfter: .seconds(seconds ?? 30))
        case 404 where isHistory, 400 where paged:
            return BackendError.cursorInvalid
        case 404:
            return GmailError.notFound
        case 500...:
            return BackendError.transient(underlying: GoogleHTTPError(status: response.statusCode, code: reason))
        default:
            return BackendError.permanent(underlying: GoogleHTTPError(status: response.statusCode, code: reason))
        }
    }
}
