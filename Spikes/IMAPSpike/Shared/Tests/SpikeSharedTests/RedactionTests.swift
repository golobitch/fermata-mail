import SpikeShared
import Testing

/// The live report must carry shape, never content (task 1.3, step 5).
struct RedactionTests {
    @Test func quotedStringsBecomeLengths() {
        #expect(Redact.text(#"* LIST () "/" "Holiday plans""#) == #"* LIST () "<1 chars>" "<13 chars>""#)
    }

    @Test func literalsAreDropped() {
        #expect(Redact.text("* 3 FETCH (BODY[HEADER] {42}\r\nSubject: Dinner with Maja\r\n)") == "* 3 FETCH (BODY[HEADER] {literal, redacted}")
    }

    @Test func addressesAndCredentialsAreDropped() {
        let line = "A2 AUTHENTICATE PLAIN AHVzZXJAZXhhbXBsZS5jb20Ac2VjcmV0 failed for someone@icloud.com"
        let redacted = Redact.text(line)
        #expect(!redacted.contains("AHVzZXJ"))
        #expect(!redacted.contains("someone@icloud.com"))
    }

    @Test func messageIDIsReadFromFoldedHeaders() {
        #expect(messageIDHeader(in: Array("Message-ID:\r\n <one@replay.test>\r\n\r\n".utf8)) == "<one@replay.test>")
        #expect(messageIDHeader(in: Array("Subject: hi\r\n\r\n".utf8)) == nil)
    }
}
