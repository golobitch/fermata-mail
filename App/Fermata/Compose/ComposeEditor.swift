import AppKit
import FermataScreens
import SwiftUI

/// The message body: an AppKit NSTextView (spec section 3), on TextKit 1 so the inline
/// free-times block can be hosted at its attachment (see FreeTimesAttachment).
struct ComposeEditor: NSViewRepresentable {
    let compose: ComposeModel

    func makeCoordinator() -> Coordinator { Coordinator(compose: compose) }

    func makeNSView(context: Context) -> NSScrollView {
        let textView = Self.makeTextView(compose: compose, coordinator: context.coordinator)
        let scroll = NSScrollView()
        scroll.documentView = textView
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.drawsBackground = false
        return scroll
    }

    /// The configured text view holding the draft's body and its free-times block.
    static func makeTextView(compose: ComposeModel, coordinator: Coordinator) -> NSTextView {
        let textView = NSTextView(usingTextLayoutManager: false)
        textView.delegate = coordinator
        textView.layoutManager?.delegate = coordinator
        coordinator.textView = textView
        textView.isRichText = true
        textView.allowsUndo = true
        // Task 2.5a: a typed web address becomes a link; nothing else is detected.
        textView.isAutomaticLinkDetectionEnabled = true
        textView.isAutomaticDataDetectionEnabled = false
        textView.drawsBackground = false
        textView.textContainerInset = NSSize(width: 16, height: 18)
        textView.isVerticallyResizable = true
        textView.isHorizontallyResizable = false
        textView.autoresizingMask = [.width]
        textView.textContainer?.widthTracksTextView = true
        textView.typingAttributes = Self.bodyAttributes
        let body = Self.body(for: compose)
        body.enumerateAttribute(.attachment, in: NSRange(location: 0, length: body.length)) { value, _, _ in
            if let attachment = value as? FreeTimesAttachment { coordinator.attachments.append(attachment) }
        }
        textView.textStorage?.setAttributedString(body)
        textView.textStorage?.delegate = coordinator
        return textView
    }

    func updateNSView(_ nsView: NSScrollView, context: Context) {}

    final class Coordinator: NSObject, NSTextViewDelegate, @preconcurrency NSLayoutManagerDelegate, @preconcurrency NSTextStorageDelegate {
        weak var textView: NSTextView?
        let compose: ComposeModel?

        init(compose: ComposeModel? = nil) {
            self.compose = compose
        }

        /// Places each hosted block over its attachment once layout is done, so the block
        /// moves with the text even when its attachment is outside the area being drawn.
        func layoutManager(_ layoutManager: NSLayoutManager, didCompleteLayoutFor textContainer: NSTextContainer?, atEnd layoutFinishedFlag: Bool) {
            placeBlocks()
        }

        func placeBlocks() {
            guard let textView, let storage = textView.textStorage, let layout = textView.layoutManager,
                let container = textView.textContainer
            else { return }
            let origin = textView.textContainerOrigin
            storage.enumerateAttribute(.attachment, in: NSRange(location: 0, length: storage.length)) { value, range, _ in
                guard let attachment = value as? FreeTimesAttachment else { return }
                let glyphs = layout.glyphRange(forCharacterRange: NSRange(location: range.location, length: 1), actualCharacterRange: nil)
                let frame = layout.boundingRect(forGlyphRange: glyphs, in: container).offsetBy(dx: origin.x, dy: origin.y)
                let host = attachment.cell.hostedView()
                if host.superview !== textView { textView.addSubview(host) }
                if host.frame != frame { host.frame = frame }
            }
        }

        /// Drops the hosted block when the user deletes its attachment, and hands the text to
        /// the draft (task 2.5b).
        func textDidChange(_ notification: Notification) {
            guard let textView = notification.object as? NSTextView, let storage = textView.textStorage else { return }
            compose?.textChanged(textView.attributedString())
            var present = Set<ObjectIdentifier>()
            storage.enumerateAttribute(.attachment, in: NSRange(location: 0, length: storage.length)) { value, _, _ in
                if let attachment = value as? FreeTimesAttachment { present.insert(ObjectIdentifier(attachment)) }
            }
            for attachment in attachments where !present.contains(ObjectIdentifier(attachment)) {
                attachment.cell.removeHostedView()
            }
        }

        var attachments: [FreeTimesAttachment] = []

        /// Text pasted or dropped in keeps its words and styles but not its colours: it takes the
        /// dynamic `text` and loses any background, so a page's black on white stays readable in
        /// dark (RF-DM-3). The writer sends no colour either way.
        func textStorage(_ textStorage: NSTextStorage, didProcessEditing editedMask: NSTextStorageEditActions,
                         range editedRange: NSRange, changeInLength delta: Int) {
            guard editedMask.contains(.editedCharacters), editedRange.length > 0, !recolouring else { return }
            recolouring = true
            defer { recolouring = false }
            textStorage.removeAttribute(.backgroundColor, range: editedRange)
            textStorage.addAttribute(.foregroundColor, value: NSColor.palette(.text), range: editedRange)
        }

        /// Set while the colours above are put right, so that change isn't put right again.
        private var recolouring = false
    }

    static var bodyAttributes: [NSAttributedString.Key: Any] {
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineHeightMultiple = 1.2
        paragraph.paragraphSpacing = 12
        return [.font: NSFont.systemFont(ofSize: 14), .foregroundColor: NSColor.palette(.text), .paragraphStyle: paragraph]
    }

    /// The paragraphs before the block, the free-times block, then the rest; a store draft
    /// opens with its own text (task 2.5b).
    static func body(for compose: ComposeModel) -> NSAttributedString {
        if let text = compose.initialText { return text }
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
