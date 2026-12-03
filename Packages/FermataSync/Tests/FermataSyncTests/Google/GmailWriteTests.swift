import FermataCore
import Foundation
import Testing

@testable import FermataSync

/// Task 3.4: the Gmail write path and send, against recorded JSON.
@Suite(.timeLimit(.minutes(1))) struct GmailWriteTests {
    static let api = GmailSyncTests.api
    static let upload = "/upload/gmail/v1/users/me"
    static let batch = "POST \(api)/messages/batchModify"
    static let header = "<draft-1@example.test>"

    func backend(_ stub: StubTransport) -> GmailBackend {
        GmailBackend(accountID: UUID(), tokens: GmailSyncTests.tokens(stub), transport: stub, clock: ManualClock())
    }

    static func stub(_ routes: [String: StubTransport.Reply] = [:]) -> StubTransport {
        StubTransport(["POST /token": .fixture("token-refresh"), batch: .inline(status: 204, body: ""),
                       "GET \(api)/drafts": .fixture("drafts-none")]
            .merging(routes) { _, new in new })
    }

    static func ids(_ raw: String...) -> [RemoteMessage.ID] { raw.map { RemoteMessage.ID(rawValue: $0) } }

    static func mailbox(_ raw: String) -> RemoteMailbox.ID { RemoteMailbox.ID(rawValue: raw) }

    /// A request's JSON body.
    static func json(_ request: URLRequest) throws -> [String: Any] {
        let body = try #require(request.httpBody)
        return try #require(try JSONSerialization.jsonObject(with: body) as? [String: Any])
    }

    static func queryValue(_ request: URLRequest, _ name: String) -> String? {
        StubTransport.query(request).first { $0.name == name }?.value
    }

    static func strings(_ object: [String: Any], _ key: String) -> [String] { object[key] as? [String] ?? [] }

    static func message(to: String = "To: Ana <ana@example.test>\r\n") -> Data {
        Data("From: Me <me@example.test>\r\n\(to)Subject: Hi\r\nMessage-ID: \(header)\r\n\r\nBody\r\n".utf8)
    }

    @Test func archiveRemovesTheInboxLabel() async throws {
        let stub = Self.stub()
        try await backend(stub).apply(.move(Self.ids("m1", "m2"), to: Self.mailbox("ALL")))

        let calls = stub.requests(to: Self.batch)
        #expect(calls.count == 1)
        let body = try Self.json(calls[0])
        #expect(Self.strings(body, "ids") == ["m1", "m2"])
        #expect(Self.strings(body, "removeLabelIds") == ["INBOX"])
        #expect(Self.strings(body, "addLabelIds").isEmpty)
        #expect(calls[0].value(forHTTPHeaderField: "Content-Type") == "application/json")
    }

    @Test func deleteTrashesEachMessageOnce() async throws {
        let stub = Self.stub([
            "POST \(Self.api)/messages/m1/trash": .fixture("message-m1"),
            "POST \(Self.api)/messages/m2/trash": .fixture("message-m2"),
        ])
        // The same message, found in Inbox and in All Mail.
        try await backend(stub).apply(.move(Self.ids("m1", "m2", "m1"), to: Self.mailbox("TRASH")))

        #expect(stub.requests(to: "POST \(Self.api)/messages/m1/trash").count == 1)
        #expect(stub.requests(to: "POST \(Self.api)/messages/m2/trash").count == 1)
        #expect(stub.requests(to: Self.batch).isEmpty)
    }

    @Test func readAndStarAreLabelChanges() async throws {
        let stub = Self.stub()
        let backend = backend(stub)
        try await backend.apply(.setSeen(true, Self.ids("m1", "m1", "m2")))
        try await backend.apply(.setSeen(false, Self.ids("m1")))
        try await backend.apply(.setFlagged(true, Self.ids("m2")))
        try await backend.apply(.setFlagged(false, Self.ids("m2")))

        let bodies = try stub.requests(to: Self.batch).map(Self.json)
        #expect(bodies.count == 4)
        #expect(Self.strings(bodies[0], "ids") == ["m1", "m2"])
        #expect(Self.strings(bodies[0], "removeLabelIds") == ["UNREAD"] && Self.strings(bodies[0], "addLabelIds").isEmpty)
        #expect(Self.strings(bodies[1], "addLabelIds") == ["UNREAD"] && Self.strings(bodies[1], "removeLabelIds").isEmpty)
        #expect(Self.strings(bodies[2], "addLabelIds") == ["STARRED"] && Self.strings(bodies[2], "removeLabelIds").isEmpty)
        #expect(Self.strings(bodies[3], "removeLabelIds") == ["STARRED"] && Self.strings(bodies[3], "addLabelIds").isEmpty)
    }

    @Test func largeBatchesSplitAtAThousand() async throws {
        let stub = Self.stub()
        let many = (0..<1_001).map { RemoteMessage.ID(rawValue: "m\($0)") }
        try await backend(stub).apply(.setSeen(true, many))

        let sizes = try stub.requests(to: Self.batch).map { Self.strings(try Self.json($0), "ids").count }
        #expect(sizes == [1_000, 1])
    }

    @Test func movesToSpamLabelsAndInbox() async throws {
        let stub = Self.stub([
            "POST \(Self.api)/messages/m1/untrash": .fixture("message-m1"),
            "POST \(Self.api)/messages/m2/untrash": .fixture("not-found", status: 404),
        ])
        let backend = backend(stub)
        try await backend.apply(.move(Self.ids("m1"), to: Self.mailbox("SPAM")))
        try await backend.apply(.move(Self.ids("m1"), to: Self.mailbox("Label_7")))
        try await backend.apply(.move(Self.ids("m1", "m2"), to: Self.mailbox("INBOX")))

        let bodies = try stub.requests(to: Self.batch).map(Self.json)
        #expect(bodies.count == 3)
        #expect(Self.strings(bodies[0], "addLabelIds") == ["SPAM"] && Self.strings(bodies[0], "removeLabelIds") == ["INBOX"])
        #expect(Self.strings(bodies[1], "addLabelIds") == ["Label_7"] && Self.strings(bodies[1], "removeLabelIds") == ["INBOX"])
        // The message already gone is left out of the label change.
        #expect(Self.strings(bodies[2], "ids") == ["m1"])
        #expect(Self.strings(bodies[2], "addLabelIds") == ["INBOX"] && Self.strings(bodies[2], "removeLabelIds") == ["SPAM"])
        #expect(stub.requests(to: "POST \(Self.api)/messages/m2/untrash").count == 1)
    }

    @Test func movesToSentOrDraftsAreRefused() async throws {
        let stub = Self.stub()
        for target in ["SENT", "DRAFT"] {
            await #expect {
                try await backend(stub).apply(.move(Self.ids("m1"), to: Self.mailbox(target)))
            } throws: {
                if case BackendError.permanent(let underlying) = $0, case .notSupported = underlying as? OutboxFailure { true } else { false }
            }
        }
        #expect(stub.requests(to: Self.batch).isEmpty)
    }

    @Test func goneMessageIsSkipped() async throws {
        let stub = Self.stub([
            "POST \(Self.api)/messages/m1/trash": .fixture("not-found", status: 404),
            "POST \(Self.api)/messages/m2/trash": .fixture("message-m2"),
        ])
        try await backend(stub).apply(.move(Self.ids("m1", "m2"), to: Self.mailbox("TRASH")))
        #expect(stub.requests(to: "POST \(Self.api)/messages/m2/trash").count == 1)

        // A batch with one gone message is redone message by message, skipping that one.
        let stub2 = Self.stub([
            Self.batch: .fixture("not-found", status: 404),
            "POST \(Self.api)/messages/m1/modify": .fixture("not-found", status: 404),
            "POST \(Self.api)/messages/m2/modify": .fixture("message-m2"),
        ])
        try await backend(stub2).apply(.move(Self.ids("m1", "m2"), to: Self.mailbox("ALL")))
        let single = try #require(stub2.requests(to: "POST \(Self.api)/messages/m2/modify").first)
        #expect(Self.strings(try Self.json(single), "removeLabelIds") == ["INBOX"])
    }

    @Test func draftIsUpdatedNotDuplicated() async throws {
        let list = "GET \(Self.api)/drafts"
        let stub = Self.stub([
            list: .fixture("drafts-none"),
            "POST \(Self.upload)/drafts": .fixture("draft-d1"),
            "PUT \(Self.upload)/drafts/d1": .fixture("draft-d1"),
        ])
        let backend = backend(stub)
        let bytes = Self.message()
        try await backend.apply(.saveDraft(bytes, messageIDHeader: Self.header))
        stub.route(list, to: .fixture("drafts-one"))
        try await backend.apply(.saveDraft(bytes, messageIDHeader: Self.header))

        let created = stub.requests(to: "POST \(Self.upload)/drafts")
        let updated = stub.requests(to: "PUT \(Self.upload)/drafts/d1")
        #expect(created.count == 1)
        #expect(updated.count == 1)
        #expect(created[0].httpBody == bytes && updated[0].httpBody == bytes)
        #expect(updated[0].value(forHTTPHeaderField: "Content-Type") == "message/rfc822")
        #expect(Self.queryValue(created[0], "uploadType") == "media")
        #expect(Self.queryValue(updated[0], "uploadType") == "media")
        let search = try #require(stub.requests(to: list).first)
        #expect(Self.queryValue(search, "q") == "rfc822msgid:draft-1@example.test")
        #expect(stub.requests(to: "DELETE \(Self.api)/drafts/d1").isEmpty)
    }

    @Test func updateOfADraftThatVanishedCreatesIt() async throws {
        let stub = Self.stub([
            "GET \(Self.api)/drafts": .fixture("drafts-one"),
            "PUT \(Self.upload)/drafts/d1": .fixture("not-found", status: 404),
            "POST \(Self.upload)/drafts": .fixture("draft-d1"),
        ])
        try await backend(stub).apply(.saveDraft(Self.message(), messageIDHeader: Self.header))
        #expect(stub.requests(to: "POST \(Self.upload)/drafts").count == 1)
    }

    @Test func savingOverTwinsKeepsOneDraft() async throws {
        let stub = Self.stub([
            "GET \(Self.api)/drafts": .fixture("drafts-two"),
            "PUT \(Self.upload)/drafts/d1": .fixture("draft-d1"),
            "DELETE \(Self.api)/drafts/d2": .inline(status: 204, body: ""),
        ])
        try await backend(stub).apply(.saveDraft(Self.message(), messageIDHeader: Self.header))
        #expect(stub.requests(to: "DELETE \(Self.api)/drafts/d2").count == 1)
    }

    @Test func deleteDraftWithNoneIsDone() async throws {
        let stub = Self.stub(["GET \(Self.api)/drafts": .fixture("drafts-none")])
        try await backend(stub).apply(.deleteDraft(messageIDHeader: Self.header))
        #expect(stub.requests.filter { $0.httpMethod == "DELETE" }.isEmpty)
    }

    @Test func deleteDraftRemovesEveryMatch() async throws {
        let stub = Self.stub([
            "GET \(Self.api)/drafts": .fixture("drafts-two"),
            "DELETE \(Self.api)/drafts/d1": .inline(status: 204, body: ""),
            "DELETE \(Self.api)/drafts/d2": .fixture("not-found", status: 404),
        ])
        try await backend(stub).apply(.deleteDraft(messageIDHeader: Self.header))
        #expect(stub.requests(to: "DELETE \(Self.api)/drafts/d1").count == 1)
        #expect(stub.requests(to: "DELETE \(Self.api)/drafts/d2").count == 1)
    }

    static let sendRoute = "POST \(upload)/messages/send"
    static let sentSearch = "GET \(api)/messages?labelIds=SENT"

    static func outgoing(recipients: [EmailAddress], to: String = "To: Ana <ana@example.test>\r\n") -> OutgoingMessage {
        OutgoingMessage(messageIDHeader: header, from: EmailAddress(name: "Me", address: "me@example.test"),
                        recipients: recipients, bytes: message(to: to))
    }

    @Test func sentCopyFoundMeansNotSentAgain() async throws {
        let stub = Self.stub([
            Self.sentSearch: .fixture("messages-sent-found"), Self.sendRoute: .fixture("send-ok"),
            "GET \(Self.api)/drafts": .fixture("drafts-one"), Self.draftSend: .fixture("send-ok"),
        ])
        let id = try await backend(stub).send(Self.outgoing(recipients: [EmailAddress(name: "Ana", address: "ana@example.test")]))

        #expect(id == RemoteMessage.ID(rawValue: "sent-9"))
        #expect(stub.requests(to: Self.sendRoute).isEmpty)
        #expect(stub.requests(to: Self.draftSend).isEmpty)
        let search = try #require(stub.requests(to: Self.sentSearch).first)
        #expect(Self.queryValue(search, "q") == "rfc822msgid:draft-1@example.test")
    }

    @Test func sendUploadsTheMessageAfterSearchingSent() async throws {
        let stub = Self.stub([Self.sentSearch: .fixture("messages-sent-none"), Self.sendRoute: .fixture("send-ok")])
        let ana = EmailAddress(name: "Ana", address: "ana@example.test")
        let id = try await backend(stub).send(Self.outgoing(recipients: [ana]))

        #expect(id == RemoteMessage.ID(rawValue: "sent-1"))
        let upload = try #require(stub.requests(to: Self.sendRoute).first)
        #expect(upload.value(forHTTPHeaderField: "Content-Type") == "message/rfc822")
        #expect(Self.queryValue(upload, "uploadType") == "media")
        #expect(upload.httpBody == Self.message())
        #expect(upload.value(forHTTPHeaderField: "Authorization")?.hasPrefix("Bearer ") == true)
    }

    @Test func bccRecipientIsInTheUploadedHeaders() async throws {
        let stub = Self.stub([Self.sentSearch: .fixture("messages-sent-none"), Self.sendRoute: .fixture("send-ok")])
        let ana = EmailAddress(name: "Ana", address: "ana@example.test")
        let bob = EmailAddress(name: "Bob", address: "bob@example.test")
        let bcc = EmailAddress(name: "Ana", address: "ana@example.test")
        // Ana is in To and Bcc, so only Bob (who is in neither To nor Cc) is a Bcc line.
        let message = Self.outgoing(recipients: [ana, bob, bcc], to: "To: Ana <ana@example.test>\r\n")
        _ = try await backend(stub).send(message)

        let upload = try #require(stub.requests(to: Self.sendRoute).first)
        let text = String(decoding: try #require(upload.httpBody), as: UTF8.self)
        let headers = try #require(text.components(separatedBy: "\r\n\r\n").first)
        #expect(headers.contains("\r\nBcc: Bob <bob@example.test>"))
        #expect(!headers.contains("Bcc: Ana"))
        #expect(headers.contains("\r\nTo: Ana <ana@example.test>\r\n"))
        #expect(text.hasSuffix("\r\n\r\nBody\r\n"))
        // The bytes the engine keeps are untouched.
        #expect(!String(decoding: message.bytes, as: UTF8.self).contains("Bcc"))
    }

    @Test func bccOnlyRecipientIsWrittenAsMIMEBuilderWritesAddresses() async throws {
        let stub = Self.stub([Self.sentSearch: .fixture("messages-sent-none"), Self.sendRoute: .fixture("send-ok")])
        let ana = EmailAddress(name: "Ana", address: "ana@example.test")
        let carol = EmailAddress(name: "Novak, Carol", address: "carol@example.test")
        _ = try await backend(stub).send(Self.outgoing(recipients: [ana, carol]))

        let upload = try #require(stub.requests(to: Self.sendRoute).first)
        let text = String(decoding: try #require(upload.httpBody), as: UTF8.self)
        #expect(text.contains("\r\nBcc: \"Novak, Carol\" <carol@example.test>\r\n"))
    }

    @Test func tooLargeIsPermanentWithGooglesLimit() async throws {
        for reply in [StubTransport.Reply.fixture("send-too-large-413", status: 413), .fixture("send-too-large-400", status: 400)] {
            let stub = Self.stub([Self.sentSearch: .fixture("messages-sent-none"), Self.sendRoute: reply])
            await #expect {
                try await backend(stub).send(Self.outgoing(recipients: [EmailAddress(name: nil, address: "ana@example.test")]))
            } throws: {
                if case BackendError.permanent(let underlying) = $0, underlying as? GmailError == .tooLarge { true } else { false }
            }
        }
        #expect(OutboxFailure.reason(for: GmailError.tooLarge) == "This message is larger than Google accepts (25 MB).")
    }

    // MARK: Replies stay in their thread

    static let replyBytes = Data(
        "From: Me <me@example.test>\r\nTo: Ana <ana@example.test>\r\nSubject: Re: Hi\r\nMessage-ID: \(header)\r\nIn-Reply-To: <orig@example.test>\r\n\r\nBody\r\n".utf8)
    static let threadSearch = "GET \(api)/messages?q=rfc822msgid:orig@example.test"

    static func reply(recipients: [EmailAddress]) -> OutgoingMessage {
        OutgoingMessage(messageIDHeader: header, from: EmailAddress(name: "Me", address: "me@example.test"),
                        recipients: recipients, bytes: replyBytes)
    }

    @Test func replyIsSentIntoItsThread() async throws {
        let stub = Self.stub([
            Self.sentSearch: .fixture("messages-sent-none"), Self.threadSearch: .fixture("messages-thread-found"),
            Self.sendRoute: .fixture("send-ok"),
        ])
        let ana = EmailAddress(name: "Ana", address: "ana@example.test")
        let bob = EmailAddress(name: "Bob", address: "bob@example.test")
        let message = Self.reply(recipients: [ana, bob])
        _ = try await backend(stub).send(message)

        let upload = try #require(stub.requests(to: Self.sendRoute).first)
        #expect(Self.queryValue(upload, "uploadType") == "multipart")
        let type = try #require(upload.value(forHTTPHeaderField: "Content-Type"))
        #expect(type.hasPrefix("multipart/related; boundary="))
        let text = String(decoding: try #require(upload.httpBody), as: UTF8.self)
        #expect(text.contains("Content-Type: application/json"))
        #expect(text.contains(#"{"threadId":"t-orig"}"#))
        #expect(text.contains("Content-Type: message/rfc822\r\n\r\n" + String(decoding: GmailBackend.withBcc(message), as: UTF8.self)))
        #expect(text.contains("\r\nBcc: Bob <bob@example.test>"))
        let search = try #require(stub.requests(to: Self.threadSearch).first)
        #expect(Self.queryValue(search, "maxResults") == "1")
    }

    @Test func replyWhoseOriginalIsGoneIsSentAlone() async throws {
        let stub = Self.stub([
            Self.sentSearch: .fixture("messages-sent-none"), Self.threadSearch: .fixture("messages-sent-none"),
            Self.sendRoute: .fixture("send-ok"),
        ])
        _ = try await backend(stub).send(Self.reply(recipients: [EmailAddress(name: "Ana", address: "ana@example.test")]))

        let upload = try #require(stub.requests(to: Self.sendRoute).first)
        #expect(Self.queryValue(upload, "uploadType") == "media")
        #expect(upload.value(forHTTPHeaderField: "Content-Type") == "message/rfc822")
        #expect(upload.httpBody == Self.replyBytes)
    }

    /// Phase 3 final review C2: Gmail's own Message-IDs often hold a '+', which Google reads as a
    /// space unless it is sent as `%2B`. The stub decodes both alike, so the raw URL is checked.
    @Test func plusInAMessageIDIsEncodedInEverySearch() async throws {
        let headers = "From: Me <me@example.test>\r\nTo: Ana <ana@example.test>\r\nSubject: Re: Hi\r\n"
            + "Message-ID: <re+1@example.test>\r\nIn-Reply-To: <CA+test=x@mail.gmail.com>\r\n"
        let reply = OutgoingMessage(
            messageIDHeader: "<re+1@example.test>", from: EmailAddress(name: "Me", address: "me@example.test"),
            recipients: [EmailAddress(name: "Ana", address: "ana@example.test")], bytes: Data((headers + "\r\nBody\r\n").utf8))
        let threadSearch = "GET \(Self.api)/messages?q=rfc822msgid:CA+test=x@mail.gmail.com"
        let stub = Self.stub([
            Self.sentSearch: .fixture("messages-sent-none"), threadSearch: .fixture("messages-thread-found"),
            Self.sendRoute: .fixture("send-ok"), "GET \(Self.api)/drafts": .fixture("drafts-none"),
            "POST \(Self.upload)/drafts": .fixture("draft-d1"),
        ])
        let backend = backend(stub)
        _ = try await backend.send(reply)
        try await backend.apply(.saveDraft(reply.bytes, messageIDHeader: reply.messageIDHeader))

        let sent = try #require(stub.requests(to: Self.sentSearch).first?.url?.absoluteString)
        #expect(sent.contains("q=rfc822msgid:re%2B1@example.test"), "\(sent)")
        let threads = stub.requests(to: threadSearch).compactMap { $0.url?.absoluteString }
        #expect(threads.count == 2, "the send and the draft both look up the thread")
        for url in threads {
            #expect(url.contains("q=rfc822msgid:CA%2Btest%3Dx@mail.gmail.com"), "\(url)")
        }
        let drafts = try #require(stub.requests(to: "GET \(Self.api)/drafts").first?.url?.absoluteString)
        #expect(drafts.contains("q=rfc822msgid:re%2B1@example.test"), "\(drafts)")
        for request in stub.requests where request.url?.host == "gmail.googleapis.com" {
            #expect(request.url?.query?.contains("+") == false, "\(request.url?.absoluteString ?? "")")
        }
        let upload = try #require(stub.requests(to: Self.sendRoute).first)
        #expect(String(decoding: try #require(upload.httpBody), as: UTF8.self).contains(#"{"threadId":"t-orig"}"#), "the reply joins its thread")
    }

    @Test func replyDraftKeepsItsThread() async throws {
        let stub = Self.stub([
            "GET \(Self.api)/drafts": .fixture("drafts-none"), Self.threadSearch: .fixture("messages-thread-found"),
            "POST \(Self.upload)/drafts": .fixture("draft-d1"),
        ])
        try await backend(stub).apply(.saveDraft(Self.replyBytes, messageIDHeader: Self.header))

        let created = try #require(stub.requests(to: "POST \(Self.upload)/drafts").first)
        #expect(Self.queryValue(created, "uploadType") == "multipart")
        let text = String(decoding: try #require(created.httpBody), as: UTF8.self)
        #expect(text.contains(#"{"message":{"threadId":"t-orig"}}"#))
        #expect(text.contains("Content-Type: message/rfc822\r\n\r\n" + String(decoding: Self.replyBytes, as: UTF8.self)))
    }

    // MARK: A message whose draft is in Gmail is sent as that draft

    static let draftSend = "POST \(upload)/drafts/send"

    /// The part of a multipart upload before the message: its JSON.
    static func metadata(_ request: URLRequest) throws -> String {
        let text = String(decoding: try #require(request.httpBody), as: UTF8.self)
        let start = try #require(text.range(of: "Content-Type: application/json; charset=UTF-8\r\n\r\n"))
        let end = try #require(text.range(of: "\r\n--", range: start.upperBound..<text.endIndex))
        return String(text[start.upperBound..<end.lowerBound])
    }

    /// `drafts.send` turns the draft into the sent message in one step, so no sync pass can see the
    /// sent message beside a draft that hasn't been deleted yet, which left two rows for good.
    @Test func sendGoesOutThroughItsDraft() async throws {
        let stub = Self.stub([
            Self.sentSearch: .fixture("messages-sent-none"), "GET \(Self.api)/drafts": .fixture("drafts-one"),
            Self.draftSend: .fixture("send-ok"), Self.sendRoute: .fixture("send-ok"),
        ])
        let ana = EmailAddress(name: "Ana", address: "ana@example.test")
        let bob = EmailAddress(name: "Bob", address: "bob@example.test")
        let message = Self.outgoing(recipients: [ana, bob])
        let id = try await backend(stub).send(message)

        #expect(id == RemoteMessage.ID(rawValue: "sent-1"))
        #expect(stub.requests(to: Self.sendRoute).isEmpty)
        let upload = try #require(stub.requests(to: Self.draftSend).first)
        #expect(Self.queryValue(upload, "uploadType") == "multipart")
        #expect(upload.value(forHTTPHeaderField: "Content-Type")?.hasPrefix("multipart/related; boundary=") == true)
        #expect(try Self.metadata(upload) == #"{"id":"d1"}"#)
        let text = String(decoding: try #require(upload.httpBody), as: UTF8.self)
        #expect(text.contains("Content-Type: message/rfc822\r\n\r\n" + String(decoding: GmailBackend.withBcc(message), as: UTF8.self)))
        #expect(text.contains("\r\nBcc: Bob <bob@example.test>"))
    }

    @Test func replyThroughItsDraftKeepsItsThread() async throws {
        let stub = Self.stub([
            Self.sentSearch: .fixture("messages-sent-none"), "GET \(Self.api)/drafts": .fixture("drafts-one"),
            Self.threadSearch: .fixture("messages-thread-found"), Self.draftSend: .fixture("send-ok"),
        ])
        _ = try await backend(stub).send(Self.reply(recipients: [EmailAddress(name: "Ana", address: "ana@example.test")]))

        let upload = try #require(stub.requests(to: Self.draftSend).first)
        #expect(try Self.metadata(upload) == #"{"id":"d1","message":{"threadId":"t-orig"}}"#)
    }

    /// Gmail's search can lag behind a draft saved a moment ago; the draft this backend made is
    /// still the one sent. Sending uses it up, so the runner's draft clean-up has nothing to delete.
    @Test func draftSavedJustBeforeIsTheOneSent() async throws {
        let stub = Self.stub([
            Self.sentSearch: .fixture("messages-sent-none"), "POST \(Self.upload)/drafts": .fixture("draft-d1"),
            Self.draftSend: .fixture("send-ok"), Self.sendRoute: .fixture("send-ok"),
            "DELETE \(Self.api)/drafts/d1": .fixture("not-found", status: 404),
        ])
        let backend = backend(stub)
        let message = Self.outgoing(recipients: [EmailAddress(name: "Ana", address: "ana@example.test")])
        try await backend.apply(.saveDraft(message.bytes, messageIDHeader: Self.header))
        _ = try await backend.send(message)
        try await backend.apply(.deleteDraft(messageIDHeader: Self.header))

        let upload = try #require(stub.requests(to: Self.draftSend).first)
        #expect(try Self.metadata(upload) == #"{"id":"d1"}"#)
        #expect(stub.requests(to: Self.sendRoute).isEmpty)
        #expect(stub.requests(to: "DELETE \(Self.api)/drafts/d1").isEmpty)
    }

    /// Deleted in Gmail since the search: the message goes as a new one. Two sends' worth of quota
    /// is more than a second allows, so the clock is moved on.
    @Test func draftGoneSinceTheSearchIsSentAsANewMessage() async throws {
        let stub = Self.stub([
            Self.sentSearch: .fixture("messages-sent-none"), "GET \(Self.api)/drafts": .fixture("drafts-one"),
            Self.draftSend: .fixture("not-found", status: 404), Self.sendRoute: .fixture("send-ok"),
        ])
        let clock = ManualClock()
        let backend = GmailBackend(accountID: UUID(), tokens: GmailSyncTests.tokens(stub), transport: stub, clock: clock)
        let send = Task { try await backend.send(Self.outgoing(recipients: [EmailAddress(name: "Ana", address: "ana@example.test")])) }
        #expect(try await eventually("waiting for the quota") { clock.hasSleeper(endingIn: .seconds(1)) })
        clock.advance(by: .seconds(1))
        let id = try await send.value

        #expect(id == RemoteMessage.ID(rawValue: "sent-1"))
        #expect(stub.requests(to: Self.draftSend).count == 1)
        let upload = try #require(stub.requests(to: Self.sendRoute).first)
        #expect(upload.httpBody == Self.message())
    }

    /// A draft that 404s may be one an earlier try sent, whose answer was lost on the way back.
    /// Sent is searched again before the message goes as a new one.
    @Test func draftGoneBecauseItWasSentIsNotSentAgain() async throws {
        let stub = Self.stub([
            Self.sentSearch: .fixture("messages-sent-none"), "GET \(Self.api)/drafts": .fixture("drafts-one"),
            Self.draftSend: .fixture("not-found", status: 404), Self.sendRoute: .fixture("send-ok"),
        ])
        // Gmail's search catches up with the earlier send while this one is under way.
        let transport = BeforeEachRequest(stub) { request in
            if request.url?.path.hasSuffix("/drafts/send") == true { stub.route(Self.sentSearch, to: .fixture("messages-sent-found")) }
        }
        let backend = GmailBackend(accountID: UUID(), tokens: GmailSyncTests.tokens(stub), transport: transport, clock: ManualClock())
        let id = try await backend.send(Self.outgoing(recipients: [EmailAddress(name: "Ana", address: "ana@example.test")]))

        #expect(id == RemoteMessage.ID(rawValue: "sent-9"))
        #expect(stub.requests(to: Self.sentSearch).count == 2)
        #expect(stub.requests(to: Self.sendRoute).isEmpty)
    }

    @Test func draftTooLargeIsPermanentWithGooglesLimit() async throws {
        let stub = Self.stub([
            Self.sentSearch: .fixture("messages-sent-none"), "GET \(Self.api)/drafts": .fixture("drafts-one"),
            Self.draftSend: .fixture("send-too-large-413", status: 413), Self.sendRoute: .fixture("send-ok"),
        ])
        await #expect {
            try await backend(stub).send(Self.outgoing(recipients: [EmailAddress(name: nil, address: "ana@example.test")]))
        } throws: {
            if case BackendError.permanent(let underlying) = $0, underlying as? GmailError == .tooLarge { true } else { false }
        }
        #expect(stub.requests(to: Self.sendRoute).isEmpty)
    }
}

/// Answers through `stub`, after running `before` on each request.
private struct BeforeEachRequest: HTTPTransport {
    let stub: StubTransport
    let before: @Sendable (URLRequest) -> Void

    init(_ stub: StubTransport, before: @escaping @Sendable (URLRequest) -> Void) {
        self.stub = stub
        self.before = before
    }

    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        before(request)
        return try await stub.send(request)
    }
}
