import FermataCore
import Foundation
import Testing
@testable import FermataSync

/// Task 2.3 (RF2-5): outgoing messages follow the standards and read back unchanged.
struct MIMEBuilderTests {
    static let date = Date(timeIntervalSince1970: 1_796_000_000)
    static let me = EmailAddress(name: "Tadej Golobič", address: "tadej@icloud.test")
    static let pdf = DraftAttachment(id: UUID(), filename: "Poročilo.pdf", mimeType: "application/pdf", byteCount: 5, localPath: "/unused")
    static let pdfBytes = Data("%PDF-".utf8)

    static func draft(subject: String = "Poročilo za šolo ✅", plain: String = "Živjo,\npošiljam poročilo.\n",
                      html: String = "<p>Živjo,</p><p>pošiljam <b>poročilo</b>.</p>",
                      attachments: [DraftAttachment] = [], bcc: [EmailAddress] = []) -> Draft {
        Draft(id: UUID(), accountID: UUID(), messageIDHeader: "<draft-1@icloud.test>",
              to: [EmailAddress(name: "Ana Novak", address: "ana@example.test")], cc: [], bcc: bcc,
              subject: subject, html: html, plainText: plain, attachments: attachments,
              inReplyTo: nil, references: [], modifiedAt: date)
    }

    static func build(_ draft: Draft) -> Data {
        MIMEBuilder.build(draft, from: me, date: date, attachments: [pdf.id: pdfBytes])
    }

    static func header(_ bytes: Data) -> Data {
        guard let end = bytes.range(of: Data("\r\n\r\n".utf8)) else { return bytes }
        return bytes[..<end.upperBound]
    }

    static func lines(_ bytes: Data) -> [String] {
        String(decoding: bytes, as: UTF8.self).components(separatedBy: "\r\n")
    }

    /// Our parser turns CRLF into LF and trims the text's ends, so the round trip compares that.
    static func plain(_ text: String?) -> String? { text?.replacing("\r\n", with: "\n").trimmingCharacters(in: .whitespacesAndNewlines) }
    static func trimmed(_ text: String) -> String { text.trimmingCharacters(in: .whitespacesAndNewlines) }

    @Test func nonASCIIHeadersAreEncoded() {
        let header = Self.header(Self.build(Self.draft()))
        let text = String(decoding: header, as: UTF8.self)

        #expect(text.allSatisfy { $0.isASCII })
        #expect(text.contains("=?UTF-8?B?"))
        for line in Self.lines(header) { #expect(line.utf8.count <= 78, "\(line)") }
        let parsed = HeaderParser.parse(header)
        #expect(parsed.subject == "Poročilo za šolo ✅")
        #expect(parsed.from == Self.me)
        #expect(parsed.to == [EmailAddress(name: "Ana Novak", address: "ana@example.test")])
        #expect(parsed.messageID == "<draft-1@icloud.test>")
        #expect(parsed.date == Self.date)
    }

    @Test func attachmentFilenameUsesRFC2231() {
        let text = String(decoding: Self.build(Self.draft(attachments: [Self.pdf])), as: UTF8.self)
        #expect(text.contains("filename*=UTF-8''Poro%C4%8Dilo.pdf"))
    }

    @Test func bodyRoundTripsThroughOurParser() {
        let draft = Self.draft(attachments: [Self.pdf])
        let parsed = MIMEParser.parse(RawMessage(bytes: Self.build(draft)))

        #expect(Self.plain(parsed.plainText) == Self.trimmed(draft.plainText))
        #expect(parsed.sanitizedHTML == draft.html)
        #expect(parsed.attachments.map(\.filename) == ["Poročilo.pdf"])
    }

    @Test func plainTextAloneIsOnePart() {
        let bytes = Self.build(Self.draft(html: ""))
        #expect(!String(decoding: bytes, as: UTF8.self).contains("multipart"))
        #expect(Self.plain(MIMEParser.parse(RawMessage(bytes: bytes)).plainText) == Self.trimmed(Self.draft().plainText))
    }

    @Test func replyCarriesThreadHeaders() {
        var draft = Self.draft()
        draft.inReplyTo = "<parent@example.test>"
        draft.references = ["<root@example.test>", "<parent@example.test>"]

        let parsed = HeaderParser.parse(Self.header(Self.build(draft)))

        #expect(parsed.inReplyTo == "<parent@example.test>")
        #expect(parsed.references == ["<root@example.test>", "<parent@example.test>"])
    }

    @Test func bccIsNeverWritten() {
        let text = String(decoding: Self.build(Self.draft(bcc: [EmailAddress(name: "Secret", address: "hidden@example.test")])), as: UTF8.self)
        #expect(!text.contains("hidden@example.test"))
        #expect(!text.lowercased().contains("\r\nbcc:"))
    }

    @Test func linesAreCRLFAndWithinLimits() {
        let long = String(repeating: "Dolga vrstica brez preloma, č ", count: 70)
        let draft = Self.draft(plain: long, html: "<p>\(long)</p>", attachments: [Self.pdf])
        let bytes = [UInt8](Self.build(draft))

        for index in bytes.indices where bytes[index] == 0x0A {
            #expect(index > 0 && bytes[index - 1] == 0x0D, "a bare LF at \(index)")
        }
        for line in Self.lines(Data(bytes)) { #expect(line.utf8.count <= 998) }
        #expect(Self.plain(MIMEParser.parse(RawMessage(bytes: Data(bytes))).plainText) == Self.trimmed(long))
    }

    @Test func messageIDUsesTheSendersDomain() {
        let id = MIMEBuilder.newMessageID(domain: "icloud.com")
        #expect(id.hasPrefix("<") && id.hasSuffix("@icloud.com>"))
        #expect(MIMEBuilder.newMessageID(domain: "icloud.com") != id)
    }
}
