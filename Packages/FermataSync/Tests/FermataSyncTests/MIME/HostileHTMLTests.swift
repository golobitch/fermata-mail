import Foundation
import Testing
@testable import FermataSync

/// RF-4: markup that never closes can't stall an account's sync (final review, I4). Each page
/// is 128 KiB of one unclosed piece; a linear reading takes a fraction of a second.
@Suite(.timeLimit(.minutes(1)))
struct HostileHTMLTests {
    static func page(repeating piece: String) -> RawMessage {
        let unit = piece + "text "
        let html = String(repeating: unit, count: 128 * 1024 / unit.utf8.count)
        return RawMessage(bytes: Data("Content-Type: text/html; charset=utf-8\r\n\r\n\(html)".utf8))
    }

    @Test(arguments: ["<style>", "<script>", "<p", "<", "<a href=\"x\"", "</style"])
    func unclosedMarkupParsesQuickly(_ piece: String) {
        let message = Self.page(repeating: piece)
        let start = ContinuousClock.now
        _ = MIMEParser.parse(message)
        #expect(ContinuousClock.now - start < .seconds(2))
    }

    @Test func htmlTextKeepsItsMeaning() {
        let html = """
            <html><head><style>p { color: red }</style><script>alert(1)</script></head>
            <body><p>First&nbsp;paragraph</p><div>Second<br>line &amp; more</div><SCRIPT>x()</SCRIPT>
            <scriptx>kept</scriptx> 3 &lt; 4 &#x160;ola</body></html>
            """
        #expect(HTMLText.plainText(from: html) == "First paragraph\n\nSecond\nline & more\n\nkept 3 < 4 Šola")
    }
}
