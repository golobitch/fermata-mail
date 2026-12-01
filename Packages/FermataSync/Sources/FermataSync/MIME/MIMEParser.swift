import Foundation

/// Turns raw mail into the body and attachment list Fermata stores (task 1.4). It never throws
/// and never hangs: broken mail yields `fallbackText` (RF-4). Attachment bodies are never
/// decoded, so a huge attachment costs only a scan of its bytes.
public enum MIMEParser {
    public static let fallbackText = "Fermata couldn't read this message."
    /// Nested multiparts deeper than this are not read (RF-4).
    static let maximumDepth = 20

    public static func parse(_ raw: RawMessage) -> ParsedBody {
        var found = Found()
        walk(raw.bytes, depth: 0, path: [], into: &found)
        let html = found.html.map(HTMLSanitizer.sanitize)
        // Task 2.8: a message that is only attachments reads as empty, not as unreadable.
        let plain = found.plain ?? found.html.map(HTMLText.plainText(from:))
            ?? (found.attachments.isEmpty && raw.omittedAttachments.isEmpty ? fallbackText : "")
        return ParsedBody(
            plainText: plain, sanitizedHTML: html, snippet: Snippet.make(from: plain),
            attachments: found.attachments + raw.omittedAttachments)
    }

    private struct Found {
        var plain: String?
        var html: String?
        var attachments: [ParsedAttachment] = []
    }

    /// `path` numbers the part as IMAP numbers sections: a lone part is "1", a multipart's
    /// children "1", "2", and their children "2.1".
    private static func walk(_ entity: Data, depth: Int, path: [Int], into found: inout Found) {
        let (headerBytes, body) = split(entity)
        let fields = HeaderFields(headerBytes)
        let contentType = HeaderValue(fields.first("content-type") ?? "text/plain")
        let disposition = fields.first("content-disposition").map(HeaderValue.init)
        let encoding = fields.first("content-transfer-encoding")

        if contentType.value.hasPrefix("multipart/"), let boundary = contentType.parameters["boundary"], !boundary.isEmpty {
            guard depth < maximumDepth else { return }
            for (index, part) in parts(of: body, boundary: boundary).enumerated() {
                walk(part, depth: depth + 1, path: path + [index + 1], into: &found)
            }
            return
        }

        let type = contentType.value.hasPrefix("multipart/") ? "text/plain" : contentType.value
        let filename = disposition?.parameters["filename"] ?? contentType.parameters["name"]
        let isAttachment = disposition?.value == "attachment" || filename != nil
        if !isAttachment, type == "text/plain" || type == "text/html" || type.isEmpty {
            let text = normalised(Charsets.decode(TransferDecoding.decode(body, encoding: encoding), charset: contentType.parameters["charset"]))
            if type == "text/html" {
                if found.html == nil { found.html = text }
            } else if found.plain == nil, !text.isEmpty {
                found.plain = text
            }
            return
        }
        found.attachments.append(ParsedAttachment(
            filename: filename ?? "Untitled", mimeType: type,
            byteCount: TransferDecoding.decodedSize(of: body, encoding: encoding),
            partRef: path.isEmpty ? "1" : path.map(String.init).joined(separator: ".")))
    }

    /// Headers and body, split at the first empty line (CRLF or LF). No empty line: all headers.
    private static func split(_ entity: Data) -> (Data, Data) {
        let crlf = entity.range(of: Data([0x0D, 0x0A, 0x0D, 0x0A]))
        let lf = entity.range(of: Data([0x0A, 0x0A]))
        let separator = [crlf, lf].compactMap { $0 }.min { $0.lowerBound < $1.lowerBound }
        guard let separator else { return (entity, Data()) }
        return (entity[entity.startIndex..<separator.lowerBound], entity[separator.upperBound...])
    }

    /// The parts between `--boundary` lines, up to `--boundary--`.
    private static func parts(of body: Data, boundary: String) -> [Data] {
        let delimiter = Data(("--" + boundary).utf8)
        var parts: [Data] = []
        var cursor = body.startIndex
        var partStart: Data.Index?
        while cursor < body.endIndex, let found = body.range(of: delimiter, in: cursor..<body.endIndex) {
            let atLineStart = found.lowerBound == body.startIndex || body[found.lowerBound - 1] == 0x0A
            // RFC 2046: the boundary ends the line (or is followed by "--"); "--b1" is not "--b10".
            let next = found.upperBound < body.endIndex ? body[found.upperBound] : 0x0A
            let closes = body[found.upperBound...].starts(with: [UInt8(ascii: "-"), UInt8(ascii: "-")])
            let endsHere = closes || [0x0D, 0x0A, 0x20, 0x09].contains(next)
            guard atLineStart, endsHere else {
                cursor = found.upperBound
                continue
            }
            if let start = partStart {
                var end = found.lowerBound
                if end > start, body[end - 1] == 0x0A { end -= 1 }
                if end > start, body[end - 1] == 0x0D { end -= 1 }
                parts.append(body[start..<end])
            }
            let closing = body[found.upperBound...].starts(with: [UInt8(ascii: "-"), UInt8(ascii: "-")])
            if closing { break }
            guard let lineEnd = body[found.upperBound...].firstIndex(of: 0x0A) else { break }
            partStart = lineEnd + 1
            cursor = lineEnd + 1
        }
        return parts
    }

    /// LF line endings, trailing whitespace trimmed.
    private static func normalised(_ text: String) -> String {
        text.replacing("\r\n", with: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
