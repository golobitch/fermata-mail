import FermataCore
import Foundation
import Network
import Testing
@testable import FermataSync

/// Task 1.5: the IMAP read path against scripted sessions shaped like iCloud's.
@Suite(.timeLimit(.minutes(1)))
struct IMAPBackendTests {
    static let address = "ana@icloud.test"
    static let validity: UInt32 = 1_435_182_702

    func backend(_ connections: ReplayConnections) -> IMAPBackend {
        IMAPBackend(accountID: UUID(), server: .iCloud(address: Self.address), password: { IMAPScript.password },
                    connector: connections.connector)
    }

    /// What the client sent on connection `index`; empty when that connection never opened.
    func clientLines(_ connections: ReplayConnections, _ index: Int = 0) async -> [String] {
        let servers = connections.servers
        guard servers.indices.contains(index) else { return [] }
        return await servers[index].clientLines
    }

    // MARK: Signing in

    @Test func signsInWithPlainAndTheFullAddress() async throws {
        let connections = ReplayConnections(IMAPScript.signIn + IMAPScript.list([("\\HasNoChildren", "INBOX")]))
        _ = try await backend(connections).listMailboxes()
        let auth = try #require(await clientLines(connections).first { $0.uppercased().contains("AUTHENTICATE PLAIN") })
        let encoded = try #require(auth.split(separator: " ").last)
        let decoded = try #require(Data(base64Encoded: String(encoded)))
        #expect(decoded == Data([0] + Array(Self.address.utf8) + [0] + Array(IMAPScript.password.utf8)))
    }

    @Test func refusedSignInNeedsSignIn() async throws {
        let connections = ReplayConnections([
            .server("* OK [CAPABILITY IMAP4rev1 SASL-IR AUTH=PLAIN] Replay ready\r\n"),
            .client("AUTHENTICATE PLAIN"),
            .server("<tag> NO [AUTHENTICATIONFAILED] Authentication Failed\r\n"),
        ])
        do {
            _ = try await backend(connections).listMailboxes()
            Issue.record("expected needsSignIn")
        } catch let error as BackendError {
            guard case .needsSignIn = error else { Issue.record("got \(error)"); return }
        }
    }

    @Test func passwordIsInNoError() async throws {
        let connections = ReplayConnections([
            .server("* OK [CAPABILITY IMAP4rev1 SASL-IR AUTH=PLAIN] Replay ready\r\n"),
            .client("AUTHENTICATE PLAIN"),
            .server("<tag> NO [AUTHENTICATIONFAILED] Authentication Failed\r\n"),
        ])
        do {
            _ = try await backend(connections).listMailboxes()
            Issue.record("expected a refusal")
        } catch {
            let encoded = Data([0] + Array(Self.address.utf8) + [0] + Array(IMAPScript.password.utf8)).base64EncodedString()
            for text in [String(describing: error), String(reflecting: error)] {
                #expect(!text.contains(IMAPScript.password))
                #expect(!text.contains(encoded))
            }
        }
    }

    // MARK: Mailboxes

    @Test func listsMailboxesWithRolesFromNames() async throws {
        let connections = ReplayConnections(IMAPScript.signIn + IMAPScript.list([
            ("\\HasNoChildren", "INBOX"), ("\\HasNoChildren", "Sent Messages"), ("\\HasNoChildren", "Drafts"),
            ("\\HasNoChildren", "Deleted Messages"), ("\\HasNoChildren", "Junk"), ("\\HasNoChildren", "Archive"),
            ("\\HasNoChildren", "Notes"), ("\\Noselect \\HasChildren", "Projects"), ("\\HasNoChildren", "Projects/&AWA-ola"),
        ]))
        let mailboxes = try await backend(connections).listMailboxes()
        #expect(mailboxes.map(\.name) == ["INBOX", "Sent Messages", "Drafts", "Deleted Messages", "Junk", "Archive", "Projects/Šola"])
        #expect(mailboxes.map(\.role) == [.inbox, .sent, .drafts, .trash, .junk, .archive, nil])
        #expect(mailboxes.last?.id.rawValue == "Projects/&AWA-ola", "selects by the server's own name")
    }

    // MARK: Header sync

    @Test func firstSyncFetchesNewestFirstInBatches() async throws {
        let mail = [IMAPScript.Mail(uid: 450, messageID: "<450@x>")]
        let connections = ReplayConnections(
            IMAPScript.signIn
                + IMAPScript.select(next: 451, exists: 450) + IMAPScript.search("1:450") + IMAPScript.fetchHeaders(mail)
                + IMAPScript.select(next: 451, exists: 450) + IMAPScript.fetchHeaders(mail),
            IMAPScript.signIn + IMAPScript.select(next: 451, exists: 450) + IMAPScript.fetchHeaders(mail))
        let first = backend(connections)
        let inbox = RemoteMailbox.ID(rawValue: "INBOX")

        let batch1 = try await first.fetchChanges(in: inbox, since: nil)
        let batch2 = try await first.fetchChanges(in: inbox, since: batch1.cursor)
        let batch3 = try await backend(connections).fetchChanges(in: inbox, since: batch2.cursor)

        #expect([batch1.hasMore, batch2.hasMore, batch3.hasMore] == [true, true, false])
        let fetches = (await clientLines(connections, 0) + (await clientLines(connections, 1))).filter { $0.uppercased().contains("UID FETCH") }
        #expect(fetches.count == 3)
        #expect(fetches[0].contains("UID FETCH 251:450"))
        #expect(fetches[1].contains("UID FETCH 51:250"))
        #expect(fetches[2].contains("UID FETCH 1:50"))
    }

    @Test func headersBecomeIncomingMessages() async throws {
        let connections = ReplayConnections(
            IMAPScript.signIn + IMAPScript.select(next: 8, exists: 1) + IMAPScript.search("7")
                + IMAPScript.fetchHeaders([IMAPScript.Mail(
                    uid: 7, messageID: "<seven@x>", subject: "=?UTF-8?Q?Izlet_na_So=C4=8Do?=", flags: "\\Flagged",
                    extraHeaders: "References: <a@x> <b@x>\r\nIn-Reply-To: <b@x>\r\nList-ID: News <news.example.test>\r\nList-Unsubscribe: <https://example.test/u>\r\n",
                    date: nil)]))
        let changes = try await backend(connections).fetchChanges(in: RemoteMailbox.ID(rawValue: "INBOX"), since: nil)
        let message = try #require(changes.upserted.first)
        #expect(message.remoteUID == "\(Self.validity)-7-INBOX")
        #expect(message.subject == "Izlet na Sočo")
        #expect(message.messageIDHeader == "<seven@x>")
        #expect(message.references == ["<a@x>", "<b@x>"])
        #expect(message.inReplyTo == "<b@x>")
        #expect(message.listID == "News <news.example.test>")
        #expect(message.listUnsubscribe == "<https://example.test/u>")
        #expect(message.from == EmailAddress(name: "Ana Novak", address: "ana@example.test"))
        #expect(!message.isRead && message.isFlagged)
        #expect(message.date == Date(timeIntervalSince1970: 1_796_202_000), "no Date header: INTERNALDATE 2 Dec 2026 09:00 UTC")
    }

    @Test func incrementalSyncReadsChangedSinceAndVanished() async throws {
        let cursor = IMAPCursor(uidValidity: Self.validity, highestModSeq: 1000, uidNext: 451, pending: []).syncCursor
        let connections = ReplayConnections(
            IMAPScript.signIn + IMAPScript.select(next: 453, modSeq: 1005, exists: 452)
                + [
                    .client("FETCH"),
                    .server("* 3 FETCH (UID 7 FLAGS (\\Flagged) MODSEQ (1003))\r\n"),
                    .server("* VANISHED (EARLIER) 9\r\n"),
                    .server("<tag> OK FETCH completed\r\n"),
                ]
                + IMAPScript.search("451:452")
                + IMAPScript.fetchHeaders([IMAPScript.Mail(uid: 451, messageID: "<451@x>"), IMAPScript.Mail(uid: 452, messageID: "<452@x>")]))
        let changes = try await backend(connections).fetchChanges(in: RemoteMailbox.ID(rawValue: "INBOX"), since: cursor)

        #expect(changes.flagChanges == [FlagChange(remoteUID: "\(Self.validity)-7-INBOX", isRead: false, isFlagged: true)])
        #expect(changes.removedRemoteUIDs == ["\(Self.validity)-9-INBOX"])
        #expect(changes.upserted.map(\.messageIDHeader) == ["<451@x>", "<452@x>"])
        #expect(!changes.hasMore)
        let next = try #require(IMAPCursor(changes.cursor))
        #expect(next.uidNext == 453 && next.highestModSeq == 1005 && next.pending == nil)
        let changedSince = try #require(await clientLines(connections).first { $0.uppercased().contains("CHANGEDSINCE") })
        #expect(changedSince.uppercased().contains("CHANGEDSINCE 1000"))
    }

    /// iCloud answers ENABLE QRESYNC with a plain OK; QRESYNC is still used (VANISHED requested).
    @Test func qresyncWorksWithoutAnEnabledResponse() async throws {
        let cursor = IMAPCursor(uidValidity: Self.validity, highestModSeq: 1000, uidNext: 451, pending: []).syncCursor
        let connections = ReplayConnections(
            IMAPScript.signIn + IMAPScript.select(next: 451, modSeq: 1000, exists: 450)
                + [.client("FETCH"), .server("<tag> OK FETCH completed\r\n")])
        _ = try await backend(connections).fetchChanges(in: RemoteMailbox.ID(rawValue: "INBOX"), since: cursor)
        let changedSince = try #require(await clientLines(connections).first { $0.uppercased().contains("CHANGEDSINCE") })
        #expect(changedSince.uppercased().contains("VANISHED"))
    }

    /// RF-2
    @Test func uidValidityChangeThrowsCursorInvalid() async throws {
        let cursor = IMAPCursor(uidValidity: 1, highestModSeq: 1000, uidNext: 451, pending: []).syncCursor
        let connections = ReplayConnections(IMAPScript.signIn + IMAPScript.select(validity: 2, next: 451, exists: 450))
        do {
            _ = try await backend(connections).fetchChanges(in: RemoteMailbox.ID(rawValue: "INBOX"), since: cursor)
            Issue.record("expected cursorInvalid")
        } catch let error as BackendError {
            guard case .cursorInvalid = error else { Issue.record("got \(error)"); return }
        }
    }

    // MARK: Bodies

    static let plainStructure = "(\"TEXT\" \"PLAIN\" (\"CHARSET\" \"UTF-8\") NIL NIL \"7BIT\" 12 1 NIL NIL NIL NIL)"

    @Test func smallBodyIsFetchedWhole() async throws {
        let message = "Content-Type: text/plain; charset=utf-8\r\n\r\nŽivjo!\r\n"
        let connections = ReplayConnections(
            IMAPScript.signIn + IMAPScript.select(next: 8, exists: 7)
                + [
                    .client("FETCH"),
                    .server("* 7 FETCH (UID 7 RFC822.SIZE 2048 BODYSTRUCTURE \(Self.plainStructure))\r\n"),
                    .server("<tag> OK FETCH completed\r\n"),
                    .client("FETCH"),
                    .server("* 7 FETCH (UID 7 BODY[] {\(message.utf8.count)}\r\n\(message))\r\n"),
                    .server("<tag> OK FETCH completed\r\n"),
                ])
        let raw = try await backend(connections).fetchBody(of: RemoteMessage.ID(rawValue: "\(Self.validity)-7-INBOX"))
        #expect(raw.bytes == Data(message.utf8))
        #expect(raw.omittedAttachments.isEmpty)
    }

    @Test func largeBodyFetchesTextPartsOnly() async throws {
        let structure = "((\"TEXT\" \"PLAIN\" (\"CHARSET\" \"UTF-8\") NIL NIL \"7BIT\" 14 1 NIL NIL NIL NIL)"
            + "(\"TEXT\" \"HTML\" (\"CHARSET\" \"UTF-8\") NIL NIL \"7BIT\" 21 1 NIL NIL NIL NIL) \"ALTERNATIVE\" (\"BOUNDARY\" \"alt\") NIL NIL NIL)"
            + "(\"APPLICATION\" \"PDF\" (\"NAME\" \"Report.pdf\") NIL NIL \"BASE64\" 6666664 NIL (\"ATTACHMENT\" (\"FILENAME\" \"Report.pdf\")) NIL NIL)"
            + " \"MIXED\" (\"BOUNDARY\" \"mix\") NIL NIL NIL"
        let plainHeader = "Content-Type: text/plain; charset=utf-8\r\n\r\n"
        let plain = "Plain version."
        let htmlHeader = "Content-Type: text/html; charset=utf-8\r\n\r\n"
        let html = "<p>HTML version.</p>"
        let connections = ReplayConnections(
            IMAPScript.signIn + IMAPScript.select(next: 8, exists: 7)
                + [
                    .client("FETCH"),
                    .server("* 7 FETCH (UID 7 RFC822.SIZE 5000000 BODYSTRUCTURE (\(structure)))\r\n"),
                    .server("<tag> OK FETCH completed\r\n"),
                    .client("FETCH"),
                    .server("* 7 FETCH (UID 7 BODY[1.1.MIME] {\(plainHeader.utf8.count)}\r\n\(plainHeader) BODY[1.1] {\(plain.utf8.count)}\r\n\(plain)"
                        + " BODY[1.2.MIME] {\(htmlHeader.utf8.count)}\r\n\(htmlHeader) BODY[1.2] {\(html.utf8.count)}\r\n\(html))\r\n"),
                    .server("<tag> OK FETCH completed\r\n"),
                ])
        let raw = try await backend(connections).fetchBody(of: RemoteMessage.ID(rawValue: "\(Self.validity)-7-INBOX"))

        let sectionFetch = try #require(await clientLines(connections).last { $0.uppercased().contains("UID FETCH") })
        #expect(sectionFetch.contains("BODY.PEEK[1.1.MIME]") && sectionFetch.contains("BODY.PEEK[1.2]"))
        #expect(!sectionFetch.contains("BODY.PEEK[2]"), "the PDF stays on the server")
        #expect(raw.omittedAttachments == [ParsedAttachment(filename: "Report.pdf", mimeType: "application/pdf", byteCount: 4_999_998, partRef: "2")])
        let parsed = MIMEParser.parse(raw)
        #expect(parsed.plainText == "Plain version.")
        #expect(parsed.sanitizedHTML?.contains("HTML version.") == true)
    }

    @Test func seventeenKilobyteBodyStructureParses() async throws {
        var parts = Self.plainStructure
        for index in 1...80 {
            let name = "attachment-\(index)-quarterly-figures-and-supporting-material.pdf"
            parts += "(\"APPLICATION\" \"PDF\" (\"NAME\" \"\(name)\") NIL NIL \"BASE64\" 1024 NIL (\"ATTACHMENT\" (\"FILENAME\" \"\(name)\")) NIL NIL)"
        }
        let structure = "(\(parts) \"MIXED\" (\"BOUNDARY\" \"big\") NIL NIL NIL)"
        #expect(structure.utf8.count > 16 * 1024)
        let message = "Content-Type: text/plain\r\n\r\nHi\r\n"
        let connections = ReplayConnections(
            IMAPScript.signIn + IMAPScript.select(next: 8, exists: 7)
                + [
                    .client("FETCH"),
                    .server("* 7 FETCH (UID 7 RFC822.SIZE 2048 BODYSTRUCTURE \(structure))\r\n"),
                    .server("<tag> OK FETCH completed\r\n"),
                    .client("FETCH"),
                    .server("* 7 FETCH (UID 7 BODY[] {\(message.utf8.count)}\r\n\(message))\r\n"),
                    .server("<tag> OK FETCH completed\r\n"),
                ])
        let raw = try await backend(connections).fetchBody(of: RemoteMessage.ID(rawValue: "\(Self.validity)-7-INBOX"))
        #expect(raw.bytes == Data(message.utf8))
    }

    /// The message left the server (moved or deleted on another device) before its body came:
    /// no body, rather than an empty one (final review, I2).
    @Test func goneMessageHasNoBody() async throws {
        let structure = "* 7 FETCH (UID 7 RFC822.SIZE 2048 BODYSTRUCTURE \(Self.plainStructure))\r\n"
        let scripts: [[ReplayStep]] = [
            [.client("FETCH"), .server("<tag> OK FETCH completed\r\n")],
            [.client("FETCH"), .server(structure), .server("<tag> OK FETCH completed\r\n"),
             .client("FETCH"), .server("<tag> OK FETCH completed\r\n")],
        ]
        for script in scripts {
            let connections = ReplayConnections(IMAPScript.signIn + IMAPScript.select(next: 8, exists: 6) + script)
            do {
                let raw = try await backend(connections).fetchBody(of: RemoteMessage.ID(rawValue: "\(Self.validity)-7-INBOX"))
                Issue.record("expected no body, got \(raw.bytes.count) bytes")
            } catch let error as BackendError {
                guard case .permanent = error else { Issue.record("got \(error)"); continue }
            }
        }
    }

    // MARK: Errors

    @Test func byeIsTransient() async throws {
        let connections = ReplayConnections(IMAPScript.signIn + [.client("LIST"), .server("* BYE Server going down\r\n"), .close])
        do {
            _ = try await backend(connections).listMailboxes()
            Issue.record("expected transient")
        } catch let error as BackendError {
            guard case .transient = error else { Issue.record("got \(error)"); return }
        }
    }

    /// Network.framework reports a dropped connection as an error before it closes (final review, I3).
    @Test func droppedConnectionIsTransient() async throws {
        let connections = ReplayConnections(IMAPScript.signIn + [.client("LIST"), .transportError])
        do {
            _ = try await backend(connections).listMailboxes()
            Issue.record("expected transient")
        } catch let error as BackendError {
            guard case .transient = error else { Issue.record("got \(error)"); return }
        }
    }

    /// Final review I7: Reply-To is among the headers fetched with each message.
    @Test func replyToIsFetched() async throws {
        var mail = IMAPScript.Mail(uid: 7, messageID: "<m7@example.test>")
        mail.extraHeaders = "Reply-To: Team <team@example.test>\r\n"
        let connections = ReplayConnections(
            IMAPScript.signIn + IMAPScript.select(next: 8, exists: 1) + IMAPScript.search("7") + IMAPScript.fetchHeaders([mail]))

        let changes = try await backend(connections).fetchChanges(in: RemoteMailbox.ID(rawValue: "INBOX"), since: nil)

        #expect(changes.upserted.first?.replyTo == [EmailAddress(name: "Team", address: "team@example.test")])
        let fetch = try #require(await clientLines(connections).last { $0.uppercased().contains("UID FETCH") })
        #expect(fetch.uppercased().contains("REPLY-TO"))
    }

    // MARK: Inline images (task 2.7a)

    /// Image parts with a Content-ID come back decoded; SVG and parts over 2 MiB stay behind.
    @Test func inlinePartsAreFetchedByContentID() async throws {
        let structure = "(\"TEXT\" \"HTML\" (\"CHARSET\" \"UTF-8\") NIL NIL \"7BIT\" 40 1 NIL NIL NIL NIL)"
            + "(\"IMAGE\" \"PNG\" NIL \"<logo@example.test>\" NIL \"BASE64\" 8 NIL NIL NIL NIL)"
            + "(\"IMAGE\" \"SVG+XML\" NIL \"<vector@example.test>\" NIL \"BASE64\" 8 NIL NIL NIL NIL)"
            + "(\"IMAGE\" \"JPEG\" NIL \"<big@example.test>\" NIL \"BASE64\" 4000000 NIL NIL NIL NIL)"
            + "(\"APPLICATION\" \"PDF\" NIL NIL NIL \"BASE64\" 8 NIL NIL NIL NIL)"
            + " \"RELATED\" (\"BOUNDARY\" \"rel\") NIL NIL NIL"
        let connections = ReplayConnections(
            IMAPScript.signIn + IMAPScript.select(next: 8, exists: 7)
                + [
                    .client("FETCH"),
                    .server("* 7 FETCH (UID 7 RFC822.SIZE 4000200 BODYSTRUCTURE (\(structure)))\r\n"),
                    .server("<tag> OK FETCH completed\r\n"),
                    .client("FETCH"),
                    .server("* 7 FETCH (UID 7 BODY[2] {8}\r\nAQIDBA==)\r\n"),
                    .server("<tag> OK FETCH completed\r\n"),
                ])

        let parts = try await backend(connections).inlineParts(of: RemoteMessage.ID(rawValue: "\(Self.validity)-7-INBOX"))

        #expect(parts == [InlinePart(contentID: "logo@example.test", mimeType: "image/png", data: Data([1, 2, 3, 4]))])
        let fetch = try #require(await clientLines(connections).last { $0.uppercased().contains("UID FETCH") })
        #expect(fetch.contains("BODY.PEEK[2]") && !fetch.contains("BODY.PEEK[3]") && !fetch.contains("BODY.PEEK[4]"))
    }

    // MARK: Attachments (task 2.8)

    /// A large message that is only an attachment isn't downloaded to be listed.
    @Test func largeSinglePartAttachmentIsNotDownloaded() async throws {
        let structure = "\"APPLICATION\" \"PDF\" (\"NAME\" \"Big.pdf\") NIL NIL \"BASE64\" 66666668 NIL NIL NIL NIL"
        let connections = ReplayConnections(
            IMAPScript.signIn + IMAPScript.select(next: 8, exists: 7)
                + [.client("FETCH"), .server("* 7 FETCH (UID 7 RFC822.SIZE 66666700 BODYSTRUCTURE (\(structure)))\r\n"),
                   .server("<tag> OK FETCH completed\r\n")])

        let raw = try await backend(connections).fetchBody(of: RemoteMessage.ID(rawValue: "\(Self.validity)-7-INBOX"))

        #expect(raw.omittedAttachments == [ParsedAttachment(filename: "Big.pdf", mimeType: "application/pdf", byteCount: 50_000_001, partRef: "1")])
        #expect(await clientLines(connections).filter { $0.uppercased().contains("UID FETCH") }.count == 1)
        #expect(MIMEParser.parse(raw).plainText == "")
    }

    @Test func attachmentIsFetchedByPart() async throws {
        let structure = "(\"TEXT\" \"PLAIN\" (\"CHARSET\" \"UTF-8\") NIL NIL \"7BIT\" 5 1 NIL NIL NIL NIL)"
            + "(\"APPLICATION\" \"PDF\" (\"NAME\" \"a.pdf\") NIL NIL \"BASE64\" 8 NIL NIL NIL NIL) \"MIXED\" (\"BOUNDARY\" \"m\") NIL NIL NIL"
        let connections = ReplayConnections(
            IMAPScript.signIn + IMAPScript.select(next: 8, exists: 7)
                + [.client("FETCH"), .server("* 7 FETCH (UID 7 RFC822.SIZE 200 BODYSTRUCTURE (\(structure)))\r\n"),
                   .server("<tag> OK FETCH completed\r\n"),
                   .client("FETCH"), .server("* 7 FETCH (UID 7 BODY[2] {8}\r\nAQIDBA==)\r\n"), .server("<tag> OK FETCH completed\r\n")])

        let data = try await backend(connections).attachment(partRef: "2", of: RemoteMessage.ID(rawValue: "\(Self.validity)-7-INBOX"))

        #expect(data == Data([1, 2, 3, 4]))
    }

    // MARK: Secure connection failures (task 2.0a)

    @Test func untrustedCertificateIsPermanent() async throws {
        let connections = ReplayConnections([.tlsFailure(errSSLXCertChainInvalid)])
        do {
            _ = try await backend(connections).listMailboxes()
            Issue.record("expected permanent")
        } catch let error as BackendError {
            guard case .permanent = error else { Issue.record("got \(error)"); return }
            #expect(SyncFailure.reason(for: error, mailbox: nil) == "The server's certificate isn't trusted.")
        }
    }

    /// Network.framework can also fail the connect itself, before any channel exists.
    @Test func untrustedCertificateAtConnectIsPermanent() {
        let error = IMAPErrors.map(NWError.tls(errSSLXCertChainInvalid))
        guard case .permanent = error else { Issue.record("got \(error)"); return }
        #expect(SyncFailure.reason(for: error, mailbox: nil) == "The server's certificate isn't trusted.")
    }

    @Test func otherSecureConnectionFailureSaysSo() {
        let error = IMAPErrors.map(NWError.tls(errSSLPeerProtocolVersion))
        guard case .permanent = error else { Issue.record("got \(error)"); return }
        #expect(SyncFailure.reason(for: error, mailbox: nil) == "Couldn't set up a secure connection to the server.")
    }

    @Test func closedConnectionIsTransient() async throws {
        let connections = ReplayConnections(IMAPScript.signIn + [.client("LIST"), .close])
        do {
            _ = try await backend(connections).listMailboxes()
            Issue.record("expected transient")
        } catch let error as BackendError {
            guard case .transient = error else { Issue.record("got \(error)"); return }
        }
    }
}
