import FermataCore
import Foundation
import Testing
@testable import FermataSync

/// Task 1.4: headers from real mail, synthetic and Slovenian where charsets matter.
struct HeaderParserTests {
    private func parse(_ lines: String) -> ParsedHeaders {
        HeaderParser.parse(Data((lines.replacing("\n", with: "\r\n") + "\r\n\r\n").utf8))
    }

    @Test func unfoldsFoldedHeaders() {
        #expect(parse("Subject: A long\n  subject line").subject == "A long subject line")
    }

    @Test func decodesEncodedWords() {
        #expect(parse("Subject: =?UTF-8?B?xaBvbGE=?=").subject == "Šola")
        #expect(parse("Subject: =?ISO-8859-2?Q?=A9ola?=").subject == "Šola")
        #expect(parse("Subject: =?UTF-8?Q?Izlet_na?= =?UTF-8?Q?_So=C4=8Do?= jutri").subject == "Izlet na Sočo jutri")
    }

    @Test func parsesAddressLists() {
        let headers = parse("""
            From: =?UTF-8?Q?Ana_Novak?= <ana@example.test>
            To: "Novak, Ana" <ana@example.test>, luka@example.test, Team: eva@example.test, marko@example.test;, Undisclosed recipients:;
            Cc: Eva <eva@example.test>
            """)
        #expect(headers.from == EmailAddress(name: "Ana Novak", address: "ana@example.test"))
        #expect(headers.to == [
            EmailAddress(name: "Novak, Ana", address: "ana@example.test"),
            EmailAddress(name: nil, address: "luka@example.test"),
            EmailAddress(name: nil, address: "eva@example.test"),
            EmailAddress(name: nil, address: "marko@example.test"),
        ])
        #expect(headers.cc == [EmailAddress(name: "Eva", address: "eva@example.test")])
    }

    @Test func readsTheFourListHeaders() {
        let headers = parse("""
            List-Unsubscribe: <https://lists.example.test/u/1>,
             <mailto:leave@example.test>
            List-Unsubscribe-Post: List-Unsubscribe=One-Click
            List-ID: Weekly news <news.example.test>
            Authentication-Results: mx.icloud.com; dmarc=pass header.from=example.test
            """)
        #expect(headers.listUnsubscribe == "<https://lists.example.test/u/1>, <mailto:leave@example.test>")
        #expect(headers.listUnsubscribePost == "List-Unsubscribe=One-Click")
        #expect(headers.listID == "Weekly news <news.example.test>")
        #expect(headers.authentication == .pass)
    }

    @Test func readsReferencesInOrder() {
        let headers = parse("""
            Message-ID: <m@example.test>
            In-Reply-To: <c@example.test>
            References: <a@example.test> <b@example.test>
             <c@example.test>
            """)
        #expect(headers.messageID == "<m@example.test>")
        #expect(headers.inReplyTo == "<c@example.test>")
        #expect(headers.references == ["<a@example.test>", "<b@example.test>", "<c@example.test>"])
    }

    @Test func authenticationResults() {
        let cases: [(String?, Message.AuthenticationResult?)] = [
            ("mx.icloud.com; dmarc=pass header.from=example.test", .pass),
            ("mx.icloud.com; spf=pass; dmarc=fail header.from=example.test", .fail),
            ("mx.icloud.com; spf=fail smtp.mailfrom=x; dkim=fail header.d=x", .fail),
            ("mx.icloud.com; spf=pass; dkim=none", .noResult),
            (nil, nil),
        ]
        for (value, expected) in cases {
            let headers = parse("Subject: x" + (value.map { "\nAuthentication-Results: \($0)" } ?? ""))
            #expect(headers.authentication == expected, "\(String(describing: value))")
        }
    }

    @Test func parsesDates() {
        let expected = Date(timeIntervalSince1970: 1_796_302_800)  // 2026-12-03 13:00:00 UTC
        #expect(parse("Date: Thu, 3 Dec 2026 14:00:00 +0100").date == expected)
        #expect(parse("Date: 3 Dec 2026 14:00:00 +0100").date == expected)
        #expect(parse("Date: Thu, 03 Dec 2026 13:00:00 GMT").date == expected)
        #expect(parse("Date: Thu, 3 Dec 2026 08:00:00 EST").date == expected)
        #expect(parse("Date: sometime next week").date == nil)
    }

    /// Final review I7: replies go to Reply-To when a message names one.
    @Test func replyToIsRead() {
        let headers = HeaderParser.parse(Data("From: noreply@example.test\r\nReply-To: Team <team@example.test>, help@example.test\r\n\r\n".utf8))
        #expect(headers.replyTo == [EmailAddress(name: "Team", address: "team@example.test"), EmailAddress(name: nil, address: "help@example.test")])
    }
}
