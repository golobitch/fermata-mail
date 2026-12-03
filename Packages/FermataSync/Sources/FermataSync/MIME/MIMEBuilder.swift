import FermataCore
import Foundation

/// Builds an outgoing message from a draft (task 2.3, RF2-5):
/// - RFC 5322 headers, with RFC 2047 encoded words for anything that isn't ASCII and no header
///   line over 78 characters;
/// - text as quoted-printable UTF-8, HTML beside the plain text as `multipart/alternative`;
/// - attachments in base64, named with RFC 2231 when the name isn't ASCII;
/// - CRLF line endings throughout. Bcc is never written: it lives only in the SMTP envelope.
public enum MIMEBuilder {
    /// `attachments` holds each attachment's bytes, by its ID; one without bytes is left out.
    public static func build(_ draft: Draft, from: EmailAddress, date: Date, attachments: [DraftAttachment.ID: Data] = [:]) -> Data {
        var lines: [String] = []
        lines += field("Date", words: [dateText(date)])
        lines += field("From", words: address(from))
        if !draft.to.isEmpty { lines += field("To", words: addressList(draft.to)) }
        if !draft.cc.isEmpty { lines += field("Cc", words: addressList(draft.cc)) }
        lines += field("Subject", words: text(draft.subject))
        lines += field("Message-ID", words: [draft.messageIDHeader])
        if let inReplyTo = draft.inReplyTo { lines += field("In-Reply-To", words: [inReplyTo]) }
        if !draft.references.isEmpty { lines += field("References", words: draft.references) }
        lines.append("MIME-Version: 1.0")

        let files = draft.attachments.compactMap { attachment in attachments[attachment.id].map { (attachment, $0) } }
        var body = alternative(plain: draft.plainText, html: draft.html)
        if !files.isEmpty {
            body = multipart("mixed", [body] + files.map { attachmentPart($0.0, $0.1) })
        }
        lines += body.headers
        return Data((lines.joined(separator: "\r\n") + "\r\n\r\n" + body.content).utf8)
    }

    /// The lines of a `Bcc:` header, written as the other address headers are. Only the Gmail API
    /// send takes one, because it reads its recipients from the headers (RF3-1); the stored
    /// draft and the SMTP message never carry it.
    static func bccLines(_ addresses: [EmailAddress]) -> [String] {
        field("Bcc", words: addressList(addresses))
    }

    /// A new Message-ID in the sender's domain.
    public static func newMessageID(domain: String) -> String {
        "<\(UUID().uuidString.lowercased())@\(domain)>"
    }

    // MARK: Parts

    private struct Part {
        var headers: [String]
        var content: String
    }

    private static func alternative(plain: String, html: String) -> Part {
        let plainPart = textPart("plain", plain)
        guard !html.isEmpty else { return plainPart }
        return multipart("alternative", [plainPart, textPart("html", html)])
    }

    private static func textPart(_ subtype: String, _ text: String) -> Part {
        Part(headers: ["Content-Type: text/\(subtype); charset=utf-8", "Content-Transfer-Encoding: quoted-printable"],
             content: quotedPrintable(text))
    }

    private static func attachmentPart(_ attachment: DraftAttachment, _ data: Data) -> Part {
        let name = attachment.filename.isEmpty ? "Attachment" : attachment.filename
        let parameter = name.allSatisfy { $0.isASCII && $0 != "\"" && $0 != "\\" && !$0.isNewline }
            ? "filename=\"\(name)\""
            : "filename*=UTF-8''\(percentEncoded(name))"
        return Part(
            headers: ["Content-Type: \(attachment.mimeType)", "Content-Disposition: attachment; \(parameter)",
                      "Content-Transfer-Encoding: base64"],
            content: data.base64EncodedString(options: [.lineLength76Characters, .endLineWithCarriageReturn, .endLineWithLineFeed]))
    }

    private static func multipart(_ subtype: String, _ parts: [Part]) -> Part {
        let boundary = "Fermata-\(UUID().uuidString)"
        var content = ""
        for part in parts {
            content += "--\(boundary)\r\n" + part.headers.joined(separator: "\r\n") + "\r\n\r\n" + part.content + "\r\n"
        }
        content += "--\(boundary)--\r\n"
        return Part(headers: field("Content-Type", words: ["multipart/\(subtype);", "boundary=\"\(boundary)\""]), content: content)
    }

    // MARK: Headers

    /// "Name: words", folded at the spaces between words so no line passes 78 characters.
    private static func field(_ name: String, words: [String]) -> [String] {
        var lines: [String] = []
        var line = "\(name):"
        for word in words {
            if line.utf8.count + 1 + word.utf8.count > 78, line.contains(where: { $0 != " " }) && line != "\(name):" {
                lines.append(line)
                line = " " + word
            } else {
                line += " " + word
            }
        }
        lines.append(line)
        return lines
    }

    private static func addressList(_ addresses: [EmailAddress]) -> [String] {
        var words: [String] = []
        for (index, address) in addresses.enumerated() {
            var parts = self.address(address)
            if index < addresses.count - 1 { parts[parts.count - 1] += "," }
            words += parts
        }
        return words
    }

    private static func address(_ address: EmailAddress) -> [String] {
        guard let name = address.name, !name.isEmpty else { return [address.address] }
        let specials = Set("()<>@,;:\\\".[]")
        let display: [String] = if !name.allSatisfy({ $0.isASCII && !$0.isNewline }) {
            encodedWords(name)
        } else if name.contains(where: { specials.contains($0) }) {
            ["\"" + name.replacing("\\", with: "\\\\").replacing("\"", with: "\\\"") + "\""]
        } else {
            name.split(separator: " ").map(String.init)
        }
        return display + ["<\(address.address)>"]
    }

    /// Unstructured text such as the subject: as it is when it is plain ASCII, else encoded words.
    private static func text(_ value: String) -> [String] {
        if value.allSatisfy({ $0.isASCII && !$0.isNewline }), !value.contains("=?") {
            return value.split(separator: " ").map(String.init)
        }
        return encodedWords(value)
    }

    /// RFC 2047 B-encoded words of at most 75 characters, each holding whole characters.
    private static func encodedWords(_ value: String) -> [String] {
        var words: [String] = []
        var chunk = ""
        for character in value.replacing("\r\n", with: " ").replacing("\n", with: " ") {
            if (chunk + String(character)).utf8.count > 45 {
                words.append(encodedWord(chunk))
                chunk = ""
            }
            chunk.append(character)
        }
        if !chunk.isEmpty { words.append(encodedWord(chunk)) }
        return words
    }

    private static func encodedWord(_ text: String) -> String {
        "=?UTF-8?B?\(Data(text.utf8).base64EncodedString())?="
    }

    private static func dateText(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "EEE, dd MMM yyyy HH:mm:ss Z"
        return formatter.string(from: date)
    }

    /// RFC 2231 percent-encoding: attribute characters stay, everything else is %XX.
    private static func percentEncoded(_ value: String) -> String {
        let kept = Set("abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789!#$&+-.^_`|~".utf8)
        return value.utf8.map { kept.contains($0) ? String(UnicodeScalar($0)) : String(format: "%%%02X", $0) }.joined()
    }

    // MARK: Quoted-printable

    /// RFC 2045: lines of at most 76 characters with soft breaks, CRLF hard breaks, and
    /// whitespace at the end of a line encoded.
    static func quotedPrintable(_ text: String) -> String {
        let lines = text.replacing("\r\n", with: "\n").split(separator: "\n", omittingEmptySubsequences: false)
        return lines.map { line in
            let bytes = Array(line.utf8)
            var encoded = ""
            var length = 0
            for (index, byte) in bytes.enumerated() {
                let isLast = index == bytes.count - 1
                let literal = (byte >= 33 && byte <= 126 && byte != 61) || ((byte == 32 || byte == 9) && !isLast)
                let piece = literal ? String(UnicodeScalar(byte)) : String(format: "=%02X", byte)
                if length + piece.count > 75 {
                    encoded += "=\r\n"
                    length = 0
                }
                encoded += piece
                length += piece.count
            }
            return encoded
        }
        .joined(separator: "\r\n")
    }
}
