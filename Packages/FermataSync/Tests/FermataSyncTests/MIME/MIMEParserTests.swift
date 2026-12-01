import Foundation
import Testing
@testable import FermataSync

/// Task 1.4: bodies and attachments from raw mail, with a fallback for broken mail (RF-4).
struct MIMEParserTests {
    private func parse(_ text: String, crlf: Bool = true, omitted: [ParsedAttachment] = []) -> ParsedBody {
        let raw = crlf ? text.replacing("\n", with: "\r\n") : text
        return MIMEParser.parse(RawMessage(bytes: Data(raw.utf8), omittedAttachments: omitted))
    }

    private func bytes(_ parts: [Any]) -> Data {
        var data = Data()
        for part in parts {
            if let text = part as? String { data.append(contentsOf: text.replacing("\n", with: "\r\n").utf8) }
            if let raw = part as? [UInt8] { data.append(contentsOf: raw) }
        }
        return data
    }

    @Test func plainUTF8() {
        let body = parse("Content-Type: text/plain; charset=utf-8\n\nŽivjo, kako si?\n")
        #expect(body.plainText == "Živjo, kako si?")
        #expect(body.sanitizedHTML == nil)
    }

    @Test func quotedPrintableLatin2() {
        let message = bytes([
            "Content-Type: text/plain; charset=iso-8859-2\nContent-Transfer-Encoding: quoted-printable\n\n",
            "=A9ola je =E8udovi=\nta.\n",
        ])
        #expect(MIMEParser.parse(RawMessage(bytes: message)).plainText == "Šola je čudovita.")
    }

    @Test func htmlOnlyDerivesPlainText() {
        let html = Data("<p>Hello <b>there</b></p><p>Second&nbsp;line &amp; more</p>".utf8).base64EncodedString()
        let body = parse("Content-Type: text/html; charset=utf-8\nContent-Transfer-Encoding: base64\n\n\(html)\n")
        #expect(body.sanitizedHTML?.contains("<b>there</b>") == true)
        #expect(body.plainText?.contains("Hello there") == true)
        #expect(body.plainText?.contains("Second line & more") == true)
    }

    @Test func alternativeKeepsBoth() {
        let body = parse("""
            Content-Type: multipart/alternative; boundary="alt"

            --alt
            Content-Type: text/plain; charset=utf-8

            Plain version
            --alt
            Content-Type: text/html; charset=utf-8

            <p>HTML version</p>
            --alt--
            """)
        #expect(body.plainText == "Plain version")
        #expect(body.sanitizedHTML?.contains("HTML version") == true)
        #expect(body.attachments.isEmpty)
    }

    @Test func attachmentWithRFC2231FilenameIsListed() {
        let body = parse("""
            Content-Type: multipart/mixed; boundary=mix

            --mix
            Content-Type: text/plain

            See attached.
            --mix
            Content-Type: application/pdf
            Content-Disposition: attachment; filename*=UTF-8''Poro%C4%8Dilo.pdf
            Content-Transfer-Encoding: base64

            JVBERi0x
            --mix--
            """)
        #expect(body.plainText == "See attached.")
        #expect(body.attachments == [ParsedAttachment(filename: "Poročilo.pdf", mimeType: "application/pdf", byteCount: 6, partRef: "2")])
    }

    @Test func crlfAndLFBodiesReadAlike() {
        let message = "Subject: x\nContent-Type: text/plain\n\nLine one\nLine two\n"
        #expect(parse(message, crlf: true) == parse(message, crlf: false))
        #expect(parse(message, crlf: false).plainText == "Line one\nLine two")
    }

    @Test func snippetSkipsQuotesAndSignature() {
        let body = parse("Content-Type: text/plain\n\nHi Ana,\n\nSounds good.\n\n> On Monday you wrote:\n> old text\n\n-- \nAna Novak\n")
        #expect(body.snippet == "Hi Ana, Sounds good.")
    }

    @Test func omittedAttachmentsAreListed() {
        let pdf = ParsedAttachment(filename: "Report.pdf", mimeType: "application/pdf", byteCount: 5_000_000)
        let body = parse("Content-Type: text/plain\n\nText only.\n", omitted: [pdf])
        #expect(body.attachments == [pdf])
    }

    /// RF-4
    @Test func unknownCharsetFallsBackToUTF8() {
        #expect(parse("Content-Type: text/plain; charset=x-made-up\n\nHello Šola\n").plainText == "Hello Šola")
    }

    /// RF-4
    @Test func missingBoundaryReadsAsText() {
        #expect(parse("Content-Type: multipart/mixed\n\nSome text without parts\n").plainText?.contains("Some text without parts") == true)
    }

    /// RF-4: listed from its encoded size, never decoded, so memory stays bounded.
    @Test func fiftyMegabyteAttachmentIsListedNotDecoded() {
        let size = 50 * 1024 * 1024
        let line = String(repeating: "A", count: 76) + "\r\n"
        let lines = size / 57
        var message = Data("Content-Type: multipart/mixed; boundary=big\r\n\r\n--big\r\nContent-Type: text/plain\r\n\r\nBig file.\r\n--big\r\nContent-Type: application/zip\r\nContent-Disposition: attachment; filename=big.zip\r\nContent-Transfer-Encoding: base64\r\n\r\n".utf8)
        message.reserveCapacity(message.count + lines * line.utf8.count + 32)
        let lineData = Data(line.utf8)
        for _ in 0..<lines { message.append(lineData) }
        message.append(Data("--big--\r\n".utf8))

        let start = ContinuousClock.now
        let body = MIMEParser.parse(RawMessage(bytes: message))
        let elapsed = ContinuousClock.now - start

        #expect(elapsed < .seconds(2), "took \(elapsed)")
        #expect(body.plainText == "Big file.")
        let zip = body.attachments.first
        #expect(zip?.filename == "big.zip")
        #expect(abs(Double(zip?.byteCount ?? 0) - Double(size)) / Double(size) < 0.01)
    }

    /// RF-4
    @Test func thirtyLevelsOfNestingStopAtTwenty() {
        var message = "Content-Type: multipart/mixed; boundary=b0\n\n"
        for level in 0..<30 {
            message += "--b\(level)\nContent-Type: multipart/mixed; boundary=b\(level + 1)\n\n"
        }
        message += "--b30\nContent-Type: text/plain\n\nToo deep to read.\n--b30--\n"
        for level in (0..<30).reversed() { message += "--b\(level)--\n" }
        let body = parse(message)
        #expect(body.plainText == MIMEParser.fallbackText)
    }

    /// RF-4
    @Test(arguments: [[UInt8](), Array("Subject: only headers".utf8), [0xFF, 0xFE, 0x00, 0x80, 0x0D, 0x0A, 0x0D, 0x0A, 0xC3], Array("--lonely-boundary--\r\n".utf8)])
    func garbageNeverCrashes(_ bytes: [UInt8]) {
        let body = MIMEParser.parse(RawMessage(bytes: Data(bytes)))
        #expect(body.plainText != nil)
    }
}

/// A boundary only ends where its line ends: "--b1" must not split "--b10" or "--b1-x".
struct MIMEBoundaryTests {
    @Test func longerBoundariesDoNotSplitAPart() {
        let message = """
            Content-Type: multipart/mixed; boundary=b1\r
            \r
            --b1\r
            Content-Type: text/plain\r
            \r
            First --b10 and\r
            --b1-x is not a boundary\r
            --b1--\r

            """
        let body = MIMEParser.parse(RawMessage(bytes: Data(message.utf8)))
        #expect(body.plainText == "First --b10 and\n--b1-x is not a boundary")
    }

    // MARK: Part numbers (task 2.8)

    /// Attachments carry their part number as IMAP numbers sections, for fetching on open.
    @Test func attachmentsCarryTheirSection() {
        let message = """
            Content-Type: multipart/mixed; boundary="m"\r
            \r
            --m\r
            Content-Type: text/plain\r
            \r
            Hello\r
            --m\r
            Content-Type: multipart/mixed; boundary="n"\r
            \r
            --n\r
            Content-Type: application/pdf; name="a.pdf"\r
            \r
            AAAA\r
            --n--\r
            --m\r
            Content-Type: image/png; name="b.png"\r
            Content-Transfer-Encoding: base64\r
            \r
            AQID\r
            --m--\r
            """
        let parsed = MIMEParser.parse(RawMessage(bytes: Data(message.utf8)))
        #expect(parsed.attachments.map(\.partRef) == ["2.1", "3"])
    }

    /// A message that is only an attachment reads as empty, not as unreadable.
    @Test func attachmentOnlyMessageHasAnEmptyBody() {
        let message = "Content-Type: application/pdf; name=\"r.pdf\"\r\nContent-Transfer-Encoding: base64\r\n\r\nJVBERi0=\r\n"
        let parsed = MIMEParser.parse(RawMessage(bytes: Data(message.utf8)))
        #expect(parsed.plainText == "")
        #expect(parsed.attachments.map(\.filename) == ["r.pdf"])
        #expect(parsed.attachments.first?.partRef == "1")
    }
}
