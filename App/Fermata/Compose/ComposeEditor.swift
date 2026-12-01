import AppKit
import SwiftUI

/// The message body: an AppKit NSTextView (spec section 3), on TextKit 1 so the inline
/// free-times block can be hosted at its attachment (see FreeTimesAttachment).
struct ComposeEditor: NSViewRepresentable {
    let compose: ComposeModel

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> NSScrollView {
        let textView = NSTextView(usingTextLayoutManager: false)
        textView.delegate = context.coordinator
        textView.isRichText = true
        textView.allowsUndo = true
        textView.drawsBackground = false
        textView.textContainerInset = NSSize(width: 16, height: 18)
        textView.isVerticallyResizable = true
        textView.isHorizontallyResizable = false
        textView.autoresizingMask = [.width]
        textView.textContainer?.widthTracksTextView = true
        textView.typingAttributes = Self.bodyAttributes
        let body = Self.body(for: compose)
        body.enumerateAttribute(.attachment, in: NSRange(location: 0, length: body.length)) { value, _, _ in
            if let attachment = value as? FreeTimesAttachment { context.coordinator.attachments.append(attachment) }
        }
        textView.textStorage?.setAttributedString(body)

        let scroll = NSScrollView()
        scroll.documentView = textView
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.drawsBackground = false
        return scroll
    }

    func updateNSView(_ nsView: NSScrollView, context: Context) {}

    final class Coordinator: NSObject, NSTextViewDelegate {
        /// Drops the hosted block when the user deletes its attachment.
        func textDidChange(_ notification: Notification) {
            guard let storage = (notification.object as? NSTextView)?.textStorage else { return }
            var present = Set<ObjectIdentifier>()
            storage.enumerateAttribute(.attachment, in: NSRange(location: 0, length: storage.length)) { value, _, _ in
                if let attachment = value as? FreeTimesAttachment { present.insert(ObjectIdentifier(attachment)) }
            }
            for attachment in attachments where !present.contains(ObjectIdentifier(attachment)) {
                attachment.cell.removeHostedView()
            }
        }

        var attachments: [FreeTimesAttachment] = []
    }

    static var bodyAttributes: [NSAttributedString.Key: Any] {
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineHeightMultiple = 1.2
        paragraph.paragraphSpacing = 12
        return [.font: NSFont.systemFont(ofSize: 14), .foregroundColor: NSColor(hex: "#1D1D1F"), .paragraphStyle: paragraph]
    }

    /// The paragraphs before the block, the free-times block, then the rest.
    static func body(for compose: ComposeModel) -> NSAttributedString {
        let body = NSMutableAttributedString()
        let before = compose.paragraphsBefore.joined(separator: "\n")
        body.append(NSAttributedString(string: before + "\n", attributes: bodyAttributes))
        let block = NSMutableAttributedString(attachment: FreeTimesAttachment(freeTimes: compose.freeTimes))
        block.addAttributes(bodyAttributes, range: NSRange(location: 0, length: block.length))
        body.append(block)
        let after = compose.paragraphsAfter.joined(separator: "\n")
        body.append(NSAttributedString(string: "\n" + after, attributes: bodyAttributes))
        return body
    }
}
