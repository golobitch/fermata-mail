import FermataCore
import Foundation

extension GmailMessage {
    /// The message as the store takes it, from `format=metadata` (task 3.3a). The headers go
    /// through `HeaderParser` as a header block; the date, snippet and flags are Gmail's.
    var incoming: IncomingMessage {
        // One line per header: a value can't start a header of its own.
        let block = (payload?.headers ?? []).map { header in
            "\(header.name): \(header.value.replacing(/[\r\n]+/, with: " "))\r\n"
        }.joined()
        let headers = HeaderParser.parse(Data(block.utf8))
        let labels = Set(labelIds ?? [])
        let date = internalDate.flatMap(Double.init).map { Date(timeIntervalSince1970: $0 / 1000) }
        var message = IncomingMessage(
            remoteUID: id,
            // Plan call 3: a message without one still shows once across its labels (RF3-5).
            messageIDHeader: headers.messageID.flatMap { $0.isEmpty ? nil : $0 } ?? "<gmail.\(id)@fermata.invalid>",
            inReplyTo: headers.inReplyTo, references: headers.references, providerThreadID: threadId,
            from: headers.from ?? EmailAddress(name: nil, address: ""), to: headers.to, cc: headers.cc,
            subject: headers.subject, snippet: HTMLText.decodeEntities(snippet ?? ""),
            date: date ?? headers.date ?? Date(timeIntervalSince1970: 0),
            isRead: !labels.contains("UNREAD"), isFlagged: labels.contains("STARRED"),
            listUnsubscribe: headers.listUnsubscribe, listUnsubscribePost: headers.listUnsubscribePost, listID: headers.listID,
            authentication: headers.authentication)
        message.replyTo = headers.replyTo
        return message
    }
}

// MARK: Payload (task 3.3b)

/// base64url without padding, as Gmail writes `raw` and `data`.
enum Base64URL {
    static func decode(_ text: String) -> Data? {
        var standard = text.replacing("-", with: "+").replacing("_", with: "/")
        standard += String(repeating: "=", count: (4 - standard.count % 4) % 4)
        return Data(base64Encoded: standard)
    }
}

/// A section or part Gmail doesn't have.
enum GmailPartError: Error {
    case noSuchPart
}

extension GmailMessage.Payload {
    /// The part's header, by name.
    func header(_ name: String) -> String? {
        headers?.first { $0.name.caseInsensitiveCompare(name) == .orderedSame }?.value
    }

    /// Every leaf with its IMAP section, which numbers a multipart's children from 1 and a
    /// single-part message "1" (what the MIME parser writes as `partRef`, plan call 7). Gmail's
    /// part tree has the same shape, so position is the match. A `message/rfc822` part is a leaf
    /// in IMAP's `BODYSTRUCTURE` and here.
    func leaves(path: [Int] = []) -> [(path: [Int], part: GmailMessage.Payload)] {
        guard let children = parts, !children.isEmpty, mimeType?.lowercased() != "message/rfc822" else {
            return [(path.isEmpty ? [1] : path, self)]
        }
        return children.enumerated().flatMap { index, child in child.leaves(path: path + [index + 1]) }
    }

    /// The leaf at an IMAP section such as "2" or "2.1".
    func part(atSection section: String) -> GmailMessage.Payload? {
        let path = section.split(separator: ".", omittingEmptySubsequences: false).map { Int($0) }
        guard !path.contains(nil) else { return nil }
        return leaves().first { $0.path == path.compactMap { $0 } }?.part
    }

    var isPlainOrHTML: Bool {
        ["text/plain", "text/html"].contains(mimeType?.lowercased() ?? "") && (filename ?? "").isEmpty
    }
}

extension GmailMessage {
    /// Separates the rebuilt message's parts. base64 never holds a "." and header lines never
    /// start with "--", so no part can contain it.
    static let rebuildBoundary = "fermata.text_parts.boundary"

    /// A large message as `multipart/mixed`: the original headers without their content type
    /// and transfer encoding, then each text part with its own `Content-Type` and base64 data.
    /// `data` gives a part's bytes (it fetches an attachment ID). Every other part is described
    /// for the parser to list (plan call 7).
    func rebuilt(data: (GmailMessage.Payload) async throws -> Data) async throws -> RawMessage {
        guard let payload else { return RawMessage(bytes: Data("Content-Type: text/plain; charset=utf-8\r\n\r\n".utf8)) }
        var bytes = Data()
        for header in payload.headers ?? [] where !["content-type", "content-transfer-encoding"].contains(header.name.lowercased()) {
            bytes.append(Data("\(header.name): \(header.value.replacing(/[\r\n]+/, with: " "))\r\n".utf8))
        }
        bytes.append(Data("Content-Type: multipart/mixed; boundary=\"\(Self.rebuildBoundary)\"\r\n\r\n".utf8))
        var omitted: [ParsedAttachment] = []
        for (path, part) in payload.leaves() {
            guard part.isPlainOrHTML else {
                let name = part.filename ?? ""
                omitted.append(ParsedAttachment(
                    filename: name.isEmpty ? "Untitled" : name, mimeType: part.mimeType?.lowercased() ?? "application/octet-stream",
                    byteCount: part.body?.size ?? 0, partRef: path.map(String.init).joined(separator: ".")))
                continue
            }
            let content = try await data(part).base64EncodedString(options: [.lineLength76Characters, .endLineWithCarriageReturn, .endLineWithLineFeed])
            let type = (part.header("Content-Type") ?? part.mimeType ?? "text/plain").replacing(/[\r\n]+/, with: " ")
            bytes.append(Data("--\(Self.rebuildBoundary)\r\nContent-Type: \(type)\r\nContent-Transfer-Encoding: base64\r\n\r\n\(content)\r\n".utf8))
        }
        bytes.append(Data("--\(Self.rebuildBoundary)--\r\n".utf8))
        return RawMessage(bytes: bytes, omittedAttachments: omitted)
    }
}
