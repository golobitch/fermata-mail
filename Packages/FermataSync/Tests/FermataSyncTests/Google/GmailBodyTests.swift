import FermataCore
import Foundation
import Testing

@testable import FermataSync

/// Task 3.3b: Gmail bodies, inline images and attachments against recorded JSON.
@Suite(.timeLimit(.minutes(1))) struct GmailBodyTests {
    static let api = GmailSyncTests.api

    func backend(_ stub: StubTransport) -> GmailBackend {
        GmailBackend(accountID: UUID(), tokens: GmailSyncTests.tokens(stub), transport: stub, clock: ManualClock())
    }

    static func stub(_ routes: [String: StubTransport.Reply]) -> StubTransport {
        StubTransport(["POST /token": .fixture("token-refresh")].merging(routes) { _, new in new })
    }

    static func id(_ raw: String) -> RemoteMessage.ID { RemoteMessage.ID(rawValue: raw) }

    static let largeRoutes: [String: StubTransport.Reply] = [
        "GET \(api)/messages/l1?format=minimal": .fixture("body-large-minimal"),
        "GET \(api)/messages/l1?format=full": .fixture("body-large-full"),
        "GET \(api)/messages/l1/attachments/att-html": .fixture("body-attachment-html"),
        "GET \(api)/messages/l1/attachments/att-pdf": .fixture("body-attachment-pdf"),
    ]

    @Test func smallMessageIsFetchedRaw() async throws {
        let stub = Self.stub([
            "GET \(Self.api)/messages/s1?format=minimal": .fixture("body-small-minimal"),
            "GET \(Self.api)/messages/s1?format=raw": .fixture("body-small-raw"),
        ])
        let raw = try await backend(stub).fetchBody(of: Self.id("s1"))
        let parsed = MIMEParser.parse(raw)

        #expect(parsed.plainText == "Hello plain")
        #expect(parsed.sanitizedHTML?.contains("Hello <b>html</b>") == true)
        #expect(raw.omittedAttachments.isEmpty)
        #expect(stub.requests(to: "GET \(Self.api)/messages/s1?format=full").isEmpty)
    }

    @Test func largeMessageKeepsTextAndListsTheRest() async throws {
        let stub = Self.stub(Self.largeRoutes)
        let raw = try await backend(stub).fetchBody(of: Self.id("l1"))
        let parsed = MIMEParser.parse(raw)

        #expect(parsed.plainText == "Big plain š")
        #expect(parsed.sanitizedHTML?.contains("Big <b>html</b>") == true)
        #expect(raw.omittedAttachments == [
            ParsedAttachment(filename: "report.pdf", mimeType: "application/pdf", byteCount: 29_000_000, partRef: "2")
        ])
        #expect(parsed.attachments.contains { $0.filename == "report.pdf" && $0.partRef == "2" && $0.byteCount == 29_000_000 })
        // The original headers stay; its own content type and encoding go.
        let text = String(decoding: raw.bytes, as: UTF8.self)
        #expect(text.hasPrefix("From: Ana Novak <ana@example.test>\r\n"))
        #expect(text.contains("Subject: Big\r\n"))
        #expect(!text.contains("boundary=\"orig\"") && !text.contains("7bit"))
        // The text part held back by an attachment ID is fetched; the PDF never is.
        #expect(stub.requests(to: "GET \(Self.api)/messages/l1/attachments/att-html").count == 1)
        #expect(stub.requests(to: "GET \(Self.api)/messages/l1/attachments/att-pdf").isEmpty)
    }

    @Test func imapSectionsFindGmailParts() throws {
        let large = try JSONDecoder().decode(GmailMessage.self, from: Self.fixtureData("body-large-full")).payload!
        #expect(large.part(atSection: "2")?.filename == "report.pdf")
        #expect(large.part(atSection: "1.1")?.mimeType == "text/plain")
        #expect(large.part(atSection: "1.2")?.mimeType == "text/html")
        #expect(large.part(atSection: "3") == nil)
        #expect(large.part(atSection: "1.x") == nil)
        let single = try JSONDecoder().decode(GmailMessage.self, from: Self.fixtureData("body-single-full")).payload!
        #expect(single.part(atSection: "1")?.filename == "only.pdf")
        #expect(single.part(atSection: "1.1") == nil)
    }

    @Test func attachmentByPartRefDecodesBase64URL() async throws {
        let stub = Self.stub(Self.largeRoutes)
        let data = try await backend(stub).attachment(partRef: "2", of: Self.id("l1"))

        #expect(data == Data("%PDF-1.7".utf8) + Data([0x00, 0xFF, 0xFE, 0xFB]))
    }

    @Test func aMissingPartOrMessageIsPermanent() async throws {
        let stub = Self.stub(Self.largeRoutes.merging([
            "GET \(Self.api)/messages/gone?format=full": .inline(status: 404, body: #"{"error":{"code":404,"errors":[{"reason":"notFound"}]}}"#),
            "GET \(Self.api)/messages/gone?format=minimal": .inline(status: 404, body: #"{"error":{"code":404,"errors":[{"reason":"notFound"}]}}"#),
        ]) { _, new in new })
        let backend = backend(stub)

        for call in [
            { _ = try await backend.attachment(partRef: "9", of: Self.id("l1")) },
            { _ = try await backend.attachment(partRef: "1", of: Self.id("gone")) },
            { _ = try await backend.fetchBody(of: Self.id("gone")) },
        ] as [@Sendable () async throws -> Void] {
            do { try await call(); Issue.record("expected a throw") } catch BackendError.permanent {} catch { Issue.record("\(error)") }
        }
        #expect(try await backend.inlineParts(of: Self.id("gone")).isEmpty)
    }

    @Test func inlineImagesFollowTheLimits() async throws {
        let stub = Self.stub([
            "GET \(Self.api)/messages/i1?format=full": .fixture("body-inline-full"),
            "GET \(Self.api)/messages/i1/attachments/att-gif": .fixture("body-attachment-gif"),
        ])
        let parts = try await backend(stub).inlineParts(of: Self.id("i1"))

        // The SVG, the 3 MiB image and the image without a Content-ID are left out.
        #expect(parts.map(\.contentID) == ["logo@example.test", "pic@example.test"])
        #expect(parts.map(\.mimeType) == ["image/png", "image/gif"])
        #expect(parts[1].data == Data("GIF89a123".utf8))
        #expect(stub.requests.allSatisfy { !($0.url?.path ?? "").hasSuffix("att-svg") && !($0.url?.path ?? "").hasSuffix("att-big") })
    }

    @Test func inlineImagesStopAtTenMiB() async throws {
        let images = (1...6).map { n in
            #"{"partId":"\#(n)","mimeType":"image/png","filename":"\#(n).png","headers":[{"name":"Content-ID","value":"<c\#(n)@example.test>"}],"body":{"size":2097152,"attachmentId":"a\#(n)"}}"#
        }.joined(separator: ",")
        var routes: [String: StubTransport.Reply] = [
            "GET \(Self.api)/messages/i2?format=full": .inline(
                status: 200, body: #"{"id":"i2","payload":{"mimeType":"multipart/related","parts":[\#(images)]}}"#)
        ]
        for n in 1...6 { routes["GET \(Self.api)/messages/i2/attachments/a\(n)"] = .fixture("body-attachment-gif") }
        let stub = Self.stub(routes)
        let parts = try await backend(stub).inlineParts(of: Self.id("i2"))

        #expect(parts.count == 5)
    }

    static func fixtureData(_ name: String) throws -> Data {
        try Data(contentsOf: #require(Bundle.module.url(forResource: name, withExtension: "json", subdirectory: "Fixtures/Gmail")))
    }
}
