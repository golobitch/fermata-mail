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

    /// RF-DM-3: the theme never reaches the message. The same draft, typed into the editor in a
    /// light window and in a dark one, is written as the same HTML (spec section 13, "Compose").
    @Test func sameDraftGivesSameHTMLInLightAndDark() throws {
        let light = try Self.typedDraft(in: .aqua)
        let dark = try Self.typedDraft(in: .darkAqua)

        #expect(light == dark)
        #expect(light.html.contains("<p>Typed in the editor</p>"))
        #expect(light.html.contains("<ul><li>First</li><li>Second</li></ul>"))
        #expect(light.html.contains("<a href=\"https://example.test/plan\">"))
        #expect(light.html.contains("<blockquote><p>On "))
    }

    /// Text nobody coloured goes out with no colour, and the theme's background is never written.
    @Test func uncolouredTextIsSentWithoutColour() throws {
        for appearance in [NSAppearance.Name.aqua, .darkAqua] {
            let html = try Self.typedDraft(in: appearance).html.lowercased()
            #expect(!html.contains("color"), "\(appearance.rawValue)")
            #expect(!html.contains("background"), "\(appearance.rawValue)")
            #expect(!html.contains("style"), "\(appearance.rawValue)")
        }
    }

    /// Text pasted from elsewhere, a web page's black on white say, takes the editor's own `text`
    /// and loses its background, so it stays readable in dark and no colour of its goes out.
    @Test func pastedTextTakesTheEditorsColour() throws {
        let editor = try Self.editor(in: .darkAqua)
        defer { editor.window.close() }
        let textView = editor.textView
        let page = NSAttributedString(string: "From a web page", attributes: [
            .font: NSFont.systemFont(ofSize: 14), .foregroundColor: NSColor.black, .backgroundColor: NSColor.white,
        ])
        // A pasteboard of the test's own, so the Mac's clipboard is left alone.
        let pasteboard = NSPasteboard(name: NSPasteboard.Name("FermataTests.\(UUID().uuidString)"))
        defer { pasteboard.releaseGlobally() }
        pasteboard.clearContents()
        #expect(pasteboard.writeObjects([page]))

        textView.setSelectedRange(NSRange(location: 0, length: 0))
        #expect(textView.readSelection(from: pasteboard, type: .rtf))

        let storage = try #require(textView.textStorage)
        #expect(storage.attributedSubstring(from: NSRange(location: 0, length: page.length)).string == page.string)
        for location in [0, page.length - 1] {
            let colour = try #require(storage.attribute(.foregroundColor, at: location, effectiveRange: nil) as? NSColor)
            PaletteColourTests.expectEqual(try PaletteColourTests.resolve(colour, in: .aqua), PaletteColour.text.light, "light")
            PaletteColourTests.expectEqual(try PaletteColourTests.resolve(colour, in: .darkAqua), PaletteColour.text.dark, "dark")
            #expect(storage.attribute(.backgroundColor, at: location, effectiveRange: nil) == nil)
        }
        let html = HTMLWriter.write(textView.attributedString()).html.lowercased()
        #expect(!html.contains("color") && !html.contains("background"))
    }

    /// A reply opened in the compose editor in a window of `appearance`, then typed into: a line,
    /// a bulleted list and a link above the reply's quote.
    static func typedDraft(in appearance: NSAppearance.Name) throws -> (html: String, plainText: String) {
        let editor = try editor(in: appearance)
        defer { editor.window.close() }
        let textView = editor.textView
        textView.setSelectedRange(NSRange(location: 0, length: 0))
        textView.insertText("Typed in the editor\nFirst\nSecond\nSee ", replacementRange: textView.selectedRange())
        EditorCommands.applyLink(try #require(URL(string: "https://example.test/plan")), in: textView)
        let list = ("Typed in the editor\n" as NSString).length
        textView.setSelectedRange(NSRange(location: list, length: ("First\nSecond" as NSString).length))
        EditorCommands.toggleList(.disc, in: textView)
        return HTMLWriter.write(textView.attributedString())
    }

    /// The compose editor's text view, with the window and the coordinator that SwiftUI would
    /// keep alive in the app (the text view holds its delegates weakly).
    struct Editor {
        let textView: NSTextView
        let window: NSWindow
        let coordinator: ComposeEditor.Coordinator
    }

    /// The compose editor holding a reply to Ana, in a window of `appearance`.
    static func editor(in appearance: NSAppearance.Name) throws -> Editor {
        let model = try fixtureModel()
        let message = try #require(model.messages.first { $0.id == FixtureIDs.anaMessage })
        let account = try #require(model.accounts.first { $0.id == message.accountID })
        let start = ReplyBuilder.reply(to: message, body: model.body(of: message.id), references: [], all: false,
                                       from: account.address, ownAddresses: [account.address], calendar: model.calendar)
        let compose = ComposeModel(start: start, model: model)
        let coordinator = ComposeEditor.Coordinator(compose: compose)
        let textView = ComposeEditor.makeTextView(compose: compose, coordinator: coordinator)
        let frame = NSRect(x: 0, y: 0, width: 600, height: 400)
        let window = NSWindow(contentRect: frame, styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.appearance = NSAppearance(named: appearance)
        textView.frame = frame
        window.contentView = textView
        #expect(textView.effectiveAppearance.name == appearance)
        return Editor(textView: textView, window: window, coordinator: coordinator)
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
