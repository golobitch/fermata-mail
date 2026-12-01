import AppKit
import SwiftUI

/// The message body: a TextKit 2 NSTextView (spec section 3: AppKit for the compose editor).
struct ComposeEditor: NSViewRepresentable {
    let compose: ComposeModel

    func makeNSView(context: Context) -> NSScrollView {
        let textView = NSTextView(usingTextLayoutManager: true)
        textView.isRichText = true
        textView.allowsUndo = true
        textView.drawsBackground = false
        textView.textContainerInset = NSSize(width: 16, height: 18)
        textView.isVerticallyResizable = true
        textView.isHorizontallyResizable = false
        textView.autoresizingMask = [.width]
        textView.textContainer?.widthTracksTextView = true
        textView.typingAttributes = Self.bodyAttributes
        textView.textStorage?.setAttributedString(Self.body(for: compose))

        let scroll = NSScrollView()
        scroll.documentView = textView
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.drawsBackground = false
        return scroll
    }

    func updateNSView(_ nsView: NSScrollView, context: Context) {}

    static var bodyAttributes: [NSAttributedString.Key: Any] {
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineHeightMultiple = 1.2
        paragraph.paragraphSpacing = 12
        return [.font: NSFont.systemFont(ofSize: 14), .foregroundColor: NSColor(hex: "#1D1D1F"), .paragraphStyle: paragraph]
    }

    static func body(for compose: ComposeModel) -> NSAttributedString {
        let text = (compose.paragraphsBefore + compose.paragraphsAfter).joined(separator: "\n")
        return NSAttributedString(string: text, attributes: bodyAttributes)
    }
}
