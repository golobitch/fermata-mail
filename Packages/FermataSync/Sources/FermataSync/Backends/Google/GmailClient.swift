import Foundation

/// A Gmail answer the caller decides about (task 3.3a), beside `BackendError`.
public enum GmailError: Error, Equatable {
    /// A 404 for something other than history: the message or label is gone.
    case notFound
    /// Over the API's size limit (25 MB); `OutboxRunner` gives the reason (task 3.4).
    case tooLarge
}

/// The calls the Gmail backend makes on `https://gmail.googleapis.com/gmail/v1/users/me/`
/// (task 3.3a). Each one is paced (plan call 6), carries the account's access token, and turns
/// a failure into a `BackendError`, or a `GmailError` where the caller decides.
struct GmailClient: Sendable {
    static let base = URL(string: "https://gmail.googleapis.com/gmail/v1/users/me/")!
    /// Uploads (`messages.send`, `drafts.create`, `drafts.update` and `drafts.send`) take the message as `message/rfc822`.
    static let uploadBase = URL(string: "https://gmail.googleapis.com/upload/gmail/v1/users/me/")!
    static let pageSize = 500
    /// `messages.batchModify` takes at most 1,000 IDs.
    static let batchLimit = 1_000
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
        static let messagesModify = 5
        static let messagesTrash = 5
        static let batchModify = 50
        static let messagesSend = 100
        static let drafts = 10
        static let draftsSend = 100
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

    // MARK: Writes (task 3.4)

    /// Adds and removes labels on up to 1,000 messages at once.
    func batchModify(_ ids: [String], add: [String], remove: [String]) async throws {
        _ = try await post("messages/batchModify", json: ["ids": ids, "addLabelIds": add, "removeLabelIds": remove], cost: Cost.batchModify)
    }

    func modify(_ id: String, add: [String], remove: [String]) async throws {
        _ = try await post("messages/\(id)/modify", json: ["addLabelIds": add, "removeLabelIds": remove], cost: Cost.messagesModify)
    }

    func trash(_ id: String) async throws {
        _ = try await post("messages/\(id)/trash", json: nil, cost: Cost.messagesTrash)
    }

    func untrash(_ id: String) async throws {
        _ = try await post("messages/\(id)/untrash", json: nil, cost: Cost.messagesTrash)
    }

    /// The copy of a message in Sent, found by its Message-ID header (RF-1).
    func sentCopy(messageID: String) async throws -> String? {
        let query = [URLQueryItem(name: "labelIds", value: "SENT"), URLQueryItem(name: "q", value: Self.search(messageID: messageID)),
                     URLQueryItem(name: "maxResults", value: "1")]
        let list: GmailMessageList = try await get("messages", query: query, cost: Cost.messagesList)
        return list.messages?.first?.id
    }

    /// The thread of the message with this Message-ID, if Gmail has it (Spam and Trash aside).
    func threadID(ofMessageID messageID: String) async throws -> String? {
        let query = [URLQueryItem(name: "q", value: Self.search(messageID: messageID)), URLQueryItem(name: "maxResults", value: "1")]
        let list: GmailMessageList = try await get("messages", query: query, cost: Cost.messagesList)
        return list.messages?.first?.threadId
    }

    /// `messages.send` through the upload endpoint. Over 25 MB is `GmailError.tooLarge`.
    func send(_ bytes: Data, threadID: String?) async throws -> String {
        let message: GmailMessage = try decode(
            try await upload("messages/send", method: "POST", bytes, metadata: threadID.map { ["threadId": $0] }, cost: Cost.messagesSend))
        return message.id
    }

    /// `drafts.send` with these bytes in place of the draft's own: Gmail deletes the draft and
    /// adds the sent message in one step. Returns the sent message's ID. A draft that is gone is
    /// `GmailError.notFound`; over 25 MB is `GmailError.tooLarge`.
    func sendDraft(_ id: String, _ bytes: Data, threadID: String?) async throws -> String {
        var metadata: [String: Any] = ["id": id]
        if let threadID { metadata["message"] = ["threadId": threadID] }
        let message: GmailMessage = try decode(try await upload("drafts/send", method: "POST", bytes, metadata: metadata, cost: Cost.draftsSend))
        return message.id
    }

    /// The IDs of the drafts whose Message-ID header matches.
    func drafts(messageID: String) async throws -> [String] {
        let list: GmailDraftList = try await get(
            "drafts", query: [URLQueryItem(name: "q", value: Self.search(messageID: messageID))], cost: Cost.drafts)
        return (list.drafts ?? []).map(\.id)
    }

    func createDraft(_ bytes: Data, threadID: String?) async throws -> String {
        let draft: GmailDraft = try decode(
            try await upload("drafts", method: "POST", bytes, metadata: threadID.map { ["message": ["threadId": $0]] }, cost: Cost.drafts))
        return draft.id
    }

    func updateDraft(_ id: String, _ bytes: Data, threadID: String?) async throws {
        _ = try await upload("drafts/\(id)", method: "PUT", bytes,
                             metadata: threadID.map { ["message": ["threadId": $0]] }, cost: Cost.drafts)
    }

    func deleteDraft(_ id: String) async throws {
        _ = try await call(Self.base.appending(path: "drafts/\(id)"), method: "DELETE", cost: Cost.drafts)
    }

    /// Gmail's search for a Message-ID, without the angle brackets.
    static func search(messageID: String) -> String {
        "rfc822msgid:" + messageID.trimmingCharacters(in: CharacterSet(charactersIn: "<> \t"))
    }

    private func post(_ path: String, json: [String: [String]]?, cost: Int) async throws -> Data {
        let body = try json.map { try JSONEncoder().encode($0) }
        return try await call(Self.base.appending(path: path), method: "POST", body: body, contentType: body == nil ? nil : "application/json", cost: cost)
    }

    /// The message as `message/rfc822`. With `metadata` (a `threadId`, or the draft to send), a
    /// `multipart/related` upload: the JSON part, then the message.
    private func upload(_ path: String, method: String, _ bytes: Data, metadata: [String: Any]? = nil, cost: Int) async throws -> Data {
        var components = URLComponents(url: Self.uploadBase.appending(path: path), resolvingAgainstBaseURL: false)!
        guard let metadata else {
            components.setGoogleQuery([URLQueryItem(name: "uploadType", value: "media")])
            return try await call(components.url!, method: method, body: bytes, contentType: "message/rfc822", cost: cost)
        }
        components.setGoogleQuery([URLQueryItem(name: "uploadType", value: "multipart")])
        let boundary = "Fermata-\(UUID().uuidString)"
        var body = Data("--\(boundary)\r\nContent-Type: application/json; charset=UTF-8\r\n\r\n".utf8)
        body += try JSONSerialization.data(withJSONObject: metadata, options: .sortedKeys)
        body += Data("\r\n--\(boundary)\r\nContent-Type: message/rfc822\r\n\r\n".utf8)
        body += bytes
        body += Data("\r\n--\(boundary)--\r\n".utf8)
        return try await call(components.url!, method: method, body: body, contentType: "multipart/related; boundary=\(boundary)", cost: cost)
    }

    // MARK: Plumbing

    private func get<T: Decodable>(
        _ path: String, query: [URLQueryItem] = [], cost: Int, paged: Bool = false, isHistory: Bool = false
    ) async throws -> T {
        var components = URLComponents(url: Self.base.appending(path: path), resolvingAgainstBaseURL: false)!
        components.setGoogleQuery(query)
        return try decode(try await call(components.url!, method: "GET", cost: cost, paged: paged, isHistory: isHistory))
    }

    private func decode<T: Decodable>(_ data: Data) throws -> T {
        do { return try JSONDecoder().decode(T.self, from: data) }
        catch { throw BackendError.permanent(underlying: GoogleHTTPError(status: 200, code: "bad_response")) }
    }

    /// One call, paced. A 401 drops the access token and tries once more with a fresh one.
    private func call(
        _ url: URL, method: String, body: Data? = nil, contentType: String? = nil, cost: Int, paged: Bool = false, isHistory: Bool = false
    ) async throws -> Data {
        var (data, response) = try await send(url, method: method, body: body, contentType: contentType, cost: cost)
        if response.statusCode == 401 {
            await tokens.invalidate()
            (data, response) = try await send(url, method: method, body: body, contentType: contentType, cost: cost)
        }
        guard (200..<300).contains(response.statusCode) else {
            throw Self.error(for: response, data: data, paged: paged, isHistory: isHistory)
        }
        return data
    }

    private func send(_ url: URL, method: String, body: Data?, contentType: String?, cost: Int) async throws -> (Data, HTTPURLResponse) {
        await pacer.spend(cost)
        let token = try await tokens.accessToken()
        var request = URLRequest(url: url)
        request.httpMethod = method
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        if let body {
            request.httpBody = body
            request.setValue(contentType, forHTTPHeaderField: "Content-Type")
        }
        do { return try await transport.send(request) }
        catch is CancellationError { throw CancellationError() }
        catch { throw BackendError.transient(underlying: error) }
    }

    /// The error table of task 3.3a. The underlying error carries the status and Google's
    /// reason only, never a token.
    static func error(for response: HTTPURLResponse, data: Data, paged: Bool, isHistory: Bool) -> any Error {
        let body = try? JSONDecoder().decode(GmailErrorBody.self, from: data)
        let reason = body?.reason, message = body?.error?.message
        switch response.statusCode {
        case 401:
            return BackendError.needsSignIn
        case 403 where reason == "insufficientPermissions":
            return BackendError.needsSignIn
        case 403 where reason == "rateLimitExceeded" || reason == "userRateLimitExceeded", 429:
            let seconds = response.value(forHTTPHeaderField: "Retry-After").flatMap { Int($0.trimmingCharacters(in: .whitespaces)) }
            return BackendError.rateLimited(retryAfter: .seconds(seconds ?? 30))
        case 413:
            return GmailError.tooLarge
        case 404 where isHistory, 400 where paged:
            return BackendError.cursorInvalid
        case 400 where message?.lowercased().contains("too large") == true:
            return GmailError.tooLarge
        case 404:
            return GmailError.notFound
        case 500...:
            return BackendError.transient(underlying: GoogleHTTPError(status: response.statusCode, code: reason))
        default:
            return BackendError.permanent(underlying: GoogleHTTPError(status: response.statusCode, code: reason))
        }
    }
}
