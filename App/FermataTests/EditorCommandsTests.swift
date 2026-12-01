import AppKit
import Testing
@testable import Fermata

/// Task 2.5a: the Format menu's list and link commands on the compose editor.
struct EditorCommandsTests {
    static func editor(_ text: String) -> NSTextView {
        let textView = NSTextView(usingTextLayoutManager: false)
        textView.isRichText = true
        textView.textStorage?.setAttributedString(NSAttributedString(string: text, attributes: ComposeEditor.bodyAttributes))
        return textView
    }

    static func html(_ textView: NSTextView) -> String {
        HTMLWriter.write(textView.attributedString()).html
    }

    @Test func toggleListMarksEachParagraphThenClearsThem() {
        let textView = Self.editor("One\nTwo")
        textView.setSelectedRange(NSRange(location: 0, length: 7))

        EditorCommands.toggleList(.disc, in: textView)
        #expect(Self.html(textView) == "<ul><li>One</li><li>Two</li></ul>")

        textView.setSelectedRange(NSRange(location: 0, length: (textView.string as NSString).length))
        EditorCommands.toggleList(.disc, in: textView)
        #expect(Self.html(textView) == "<p>One</p><p>Two</p>")
    }

    @Test func numberedListCountsItsItems() {
        let textView = Self.editor("One\nTwo")
        textView.setSelectedRange(NSRange(location: 0, length: 7))

        EditorCommands.toggleList(.decimal, in: textView)

        #expect(HTMLWriter.write(textView.attributedString()).plainText == "1. One\n2. Two")
    }

    @Test func linkWrapsTheSelectionOrInsertsTheAddress() throws {
        let textView = Self.editor("See the plan")
        textView.setSelectedRange(NSRange(location: 4, length: 8))
        EditorCommands.applyLink(try #require(URL(string: "https://example.test/plan")), in: textView)
        #expect(Self.html(textView) == "<p>See <a href=\"https://example.test/plan\">the plan</a></p>")

        let empty = Self.editor("Go: ")
        empty.setSelectedRange(NSRange(location: 4, length: 0))
        EditorCommands.applyLink(try #require(URL(string: "https://example.test/")), in: empty)
        #expect(Self.html(empty) == "<p>Go: <a href=\"https://example.test/\">https://example.test/</a></p>")
    }
}
