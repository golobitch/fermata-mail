import AppKit
import SwiftUI

/// The Format menu's list and link commands, on the compose editor (task 2.5a). Bold, italic
/// and underline come from SwiftUI's `TextFormattingCommands`.
enum EditorCommands {
    /// The compose editor with keyboard focus, if any.
    static var activeTextView: NSTextView? {
        NSApp.keyWindow?.firstResponder as? NSTextView
    }

    /// Makes the selected paragraphs a list, or plain paragraphs again when they already are one.
    /// The marker is part of the text ("\t•\t"), as AppKit writes it.
    static func toggleList(_ format: NSTextList.MarkerFormat, in textView: NSTextView) {
        guard let storage = textView.textStorage else { return }
        let string = storage.string as NSString
        let selection = string.paragraphRange(for: textView.selectedRange())
        var paragraphs: [NSRange] = []
        string.enumerateSubstrings(in: selection, options: [.byParagraphs, .substringNotRequired]) { _, range, _, _ in
            paragraphs.append(range)
        }
        guard !paragraphs.isEmpty, textView.shouldChangeText(in: selection, replacementString: nil) else { return }
        let removing = paragraphs.allSatisfy { list(at: $0.location, in: storage)?.markerFormat == format }
        let list = NSTextList(markerFormat: format, options: 0)
        storage.beginEditing()
        for (index, range) in paragraphs.enumerated().reversed() {
            var length = range.length
            if let existing = Self.list(at: range.location, in: storage) {
                let marker = markerLength(existing, at: range.location, in: storage)
                storage.deleteCharacters(in: NSRange(location: range.location, length: marker))
                length -= marker
            }
            if !removing {
                let marker = "\t\(list.marker(forItemNumber: index + 1))\t"
                storage.insert(NSAttributedString(string: marker, attributes: ComposeEditor.bodyAttributes), at: range.location)
                length += (marker as NSString).length
            }
            let style = (storage.attribute(.paragraphStyle, at: min(range.location, max(storage.length - 1, 0)), effectiveRange: nil)
                as? NSParagraphStyle)?.mutableCopy() as? NSMutableParagraphStyle ?? NSMutableParagraphStyle()
            style.textLists = removing ? [] : [list]
            let paragraph = (storage.string as NSString).paragraphRange(for: NSRange(location: range.location, length: max(length, 0)))
            storage.addAttribute(.paragraphStyle, value: style, range: paragraph)
        }
        storage.endEditing()
        textView.didChangeText()
    }

    /// Links the selection to `url`; with nothing selected, inserts the address as the link.
    static func applyLink(_ url: URL, in textView: NSTextView) {
        let range = textView.selectedRange()
        guard let storage = textView.textStorage, textView.shouldChangeText(in: range, replacementString: nil) else { return }
        storage.beginEditing()
        if range.length == 0 {
            var attributes = textView.typingAttributes
            attributes[.link] = url
            storage.insert(NSAttributedString(string: url.absoluteString, attributes: attributes), at: range.location)
        } else {
            storage.addAttribute(.link, value: url, range: range)
        }
        storage.endEditing()
        textView.didChangeText()
    }

    /// Asks for an address, then links the selection to it.
    static func askForLink(in textView: NSTextView) {
        let alert = NSAlert()
        alert.messageText = "Add Link"
        alert.informativeText = "Enter the web address to link to."
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 300, height: 24))
        field.placeholderString = "https://"
        alert.accessoryView = field
        alert.addButton(withTitle: "Add Link")
        alert.addButton(withTitle: "Cancel")
        alert.window.initialFirstResponder = field
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        let text = field.stringValue.trimmingCharacters(in: .whitespaces)
        guard let url = URL(string: text.contains("://") ? text : "https://" + text), url.host() != nil else { return }
        applyLink(url, in: textView)
    }

    private static func list(at location: Int, in storage: NSTextStorage) -> NSTextList? {
        guard location < storage.length else { return nil }
        return (storage.attribute(.paragraphStyle, at: location, effectiveRange: nil) as? NSParagraphStyle)?.textLists.first
    }

    private static func markerLength(_ list: NSTextList, at location: Int, in storage: NSTextStorage) -> Int {
        let rest = (storage.string as NSString).substring(from: location)
        guard let end = rest.firstIndex(of: "\t").flatMap({ rest[rest.index(after: $0)...].firstIndex(of: "\t") }) else { return 0 }
        let candidate = String(rest[...end])
        return candidate.count <= 8 ? (candidate as NSString).length : 0
    }
}

/// Format menu additions beside SwiftUI's text formatting.
struct EditorFormatCommands: Commands {
    var body: some Commands {
        CommandGroup(after: .textFormatting) {
            Button("Bulleted List") { EditorCommands.activeTextView.map { EditorCommands.toggleList(.disc, in: $0) } }
                .keyboardShortcut("7", modifiers: [.command, .shift])
            Button("Numbered List") { EditorCommands.activeTextView.map { EditorCommands.toggleList(.decimal, in: $0) } }
                .keyboardShortcut("8", modifiers: [.command, .shift])
            Button("Add Link…") { EditorCommands.activeTextView.map { EditorCommands.askForLink(in: $0) } }
                .keyboardShortcut("k", modifiers: .command)
        }
    }
}
