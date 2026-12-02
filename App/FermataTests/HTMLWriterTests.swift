import AppKit
import FermataCore
import FermataSync
import Testing
@testable import Fermata
@testable import FermataScreens

/// Task 2.5a: the editor's text written as clean HTML and a plain-text twin (plan call 8).
struct HTMLWriterTests {
    static let body = ComposeEditor.bodyAttributes

    static func styled(_ text: String, _ extra: [NSAttributedString.Key: Any] = [:]) -> NSAttributedString {
        NSAttributedString(string: text, attributes: body.merging(extra) { $1 })
    }

    static func font(_ trait: NSFontTraitMask) -> NSFont {
        NSFontManager.shared.convert(NSFont.systemFont(ofSize: 14), toHaveTrait: trait)
    }

    static func list(_ format: NSTextList.MarkerFormat, _ items: [String]) -> NSAttributedString {
        let list = NSTextList(markerFormat: format, options: 0)
        let style = NSMutableParagraphStyle()
        style.textLists = [list]
        let text = NSMutableAttributedString()
        for (index, item) in items.enumerated() {
            text.append(styled("\t\(list.marker(forItemNumber: index + 1))\t\(item)\n", [.paragraphStyle: style]))
        }
        return text
    }

    @Test func boldItalicUnderlineAndLinks() {
        let text = NSMutableAttributedString(attributedString: Self.styled("Plain "))
        text.append(Self.styled("bold", [.font: Self.font(.boldFontMask)]))
        text.append(Self.styled(" "))
        text.append(Self.styled("italic", [.font: Self.font(.italicFontMask)]))
        text.append(Self.styled(" "))
        text.append(Self.styled("under", [.underlineStyle: NSUnderlineStyle.single.rawValue]))
        text.append(Self.styled(" "))
        text.append(Self.styled("link", [.link: URL(string: "https://example.test/a?b=1&c=2")!]))

        #expect(HTMLWriter.write(text).html
            == "<p>Plain <b>bold</b> <i>italic</i> <u>under</u> <a href=\"https://example.test/a?b=1&amp;c=2\">link</a></p>")
    }

    @Test func listsBecomeListElements() {
        let text = NSMutableAttributedString(attributedString: Self.list(.disc, ["First", "Second"]))
        text.append(Self.list(.decimal, ["One"]))
        text.append(Self.styled("After"))

        let written = HTMLWriter.write(text)

        #expect(written.html == "<ul><li>First</li><li>Second</li></ul><ol><li>One</li></ol><p>After</p>")
        #expect(written.plainText == "• First\n• Second\n1. One\nAfter")
    }

    @Test func pastedFontsAndColoursAreDropped() {
        let text = Self.styled("Pasted", [.font: NSFont(name: "Courier", size: 20)!, .foregroundColor: NSColor.red,
                                          .backgroundColor: NSColor.yellow])
        #expect(HTMLWriter.write(text).html == "<p>Pasted</p>")
    }

    @Test func plainTextTwinKeepsParagraphsAndLinks() {
        let text = NSMutableAttributedString(attributedString: Self.styled("Hello\n\nSee "))
        text.append(Self.styled("the plan", [.link: URL(string: "https://example.test/plan")!]))
        text.append(Self.styled(", or https://example.test/raw", [:]))

        let written = HTMLWriter.write(text)

        #expect(written.plainText == "Hello\n\nSee the plan (https://example.test/plan), or https://example.test/raw")
        #expect(written.html == "<p>Hello</p><p><br></p><p>See <a href=\"https://example.test/plan\">the plan</a>, or https://example.test/raw</p>")
    }

    @Test func specialCharactersAreEscaped() {
        #expect(HTMLWriter.write(Self.styled("a < b & c > d \"e\"")).html == "<p>a &lt; b &amp; c &gt; d \"e\"</p>")
    }

    @Test func quotedParagraphsBecomeABlockquote() {
        let text = NSMutableAttributedString(attributedString: Self.styled("Thanks!\n"))
        text.append(Self.styled("On Thu 3 Dec 2026, at 09:42, Ana Novak wrote:\nHi\n", [.fermataQuote: 1]))

        let written = HTMLWriter.write(text)

        #expect(written.html == "<p>Thanks!</p><blockquote><p>On Thu 3 Dec 2026, at 09:42, Ana Novak wrote:</p><p>Hi</p></blockquote>")
        #expect(written.plainText == "Thanks!\n> On Thu 3 Dec 2026, at 09:42, Ana Novak wrote:\n> Hi")
    }

    @Test func freeTimesBlockBecomesAList() throws {
        let model = try fixtureModel()
        let drafts = model.mailboxIDs(role: .drafts)
        let draft = try #require(model.messages.first { !drafts.isDisjoint(with: $0.mailboxIDs) })
        let compose = ComposeModel(draftID: draft.id, model: model)
        let offered = compose.freeTimes.slots.filter(\.isOffered)

        let written = HTMLWriter.write(ComposeEditor.body(for: compose))

        #expect(!offered.isEmpty)
        for slot in offered {
            #expect(written.html.contains("<li>\(slot.day) \(slot.time)</li>"))
            #expect(written.plainText.contains("- \(slot.day) \(slot.time)"))
        }
        #expect(!written.html.contains("\u{FFFC}") && !written.plainText.contains("\u{FFFC}"))
    }

    @Test func outputSurvivesOurSanitiser() {
        let text = NSMutableAttributedString(attributedString: Self.styled("Plain "))
        text.append(Self.styled("bold", [.font: Self.font(.boldFontMask)]))
        text.append(Self.styled(" & <link>\n", [.link: URL(string: "https://example.test/?q=\"x\"&r=1")!]))
        text.append(Self.list(.disc, ["Item"]))
        text.append(Self.styled("Quoted", [.fermataQuote: 1]))

        let html = HTMLWriter.write(text).html

        #expect(HTMLSanitizer.sanitize(html) == html)
    }
}
