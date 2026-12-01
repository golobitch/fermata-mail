import AppKit
import SwiftUI

/// The free-times block inline in the message body, between paragraphs, moving with the text.
///
/// Phase 0 finding: a TextKit 2 `NSTextAttachmentViewProvider` never loaded its view in this
/// NSTextView, so the editor runs on TextKit 1 and the attachment cell hosts the SwiftUI block
/// as a subview of the text view at the attachment's frame. Task 2.5 revisits this.
nonisolated final class FreeTimesAttachment: NSTextAttachment {
    let cell: FreeTimesAttachmentCell

    /// AppKit builds attachments on the main thread; the cell (an NSCell) is main-actor isolated.
    init(freeTimes: FreeTimesModel) {
        let cell = MainActor.assumeIsolated { FreeTimesAttachmentCell(freeTimes: freeTimes) }
        self.cell = cell
        super.init(data: nil, ofType: nil)
        nonisolated(unsafe) let attachment = self
        MainActor.assumeIsolated { attachment.attachmentCell = cell }
    }

    required init?(coder: NSCoder) { fatalError("not used") }
}

/// Reserves the block's size in the layout and keeps the hosted block over that frame.
final class FreeTimesAttachmentCell: NSTextAttachmentCell {
    private let freeTimes: FreeTimesModel
    private var host: NSView?

    init(freeTimes: FreeTimesModel) {
        self.freeTimes = freeTimes
        super.init(textCell: "")
    }

    required init(coder: NSCoder) { fatalError("not used") }

    /// Layout calls this on the main thread; the block's height needs the main actor.
    nonisolated override func cellFrame(
        for textContainer: NSTextContainer, proposedLineFragment lineFrag: NSRect,
        glyphPosition position: NSPoint, characterIndex charIndex: Int
    ) -> NSRect {
        let width = max(240, textContainer.size.width - 2 * textContainer.lineFragmentPadding)
        let freeTimes = freeTimes
        let height = MainActor.assumeIsolated { FreeTimesBlock.height(for: freeTimes, width: width) }
        return NSRect(x: 0, y: 0, width: width, height: height)
    }

    nonisolated override func cellSize() -> NSSize { NSSize(width: 480, height: 150) }

    override func draw(withFrame cellFrame: NSRect, in controlView: NSView?) {
        guard let controlView else { return }
        let host = host ?? NSHostingView(rootView: FreeTimesBlock(freeTimes: freeTimes))
        self.host = host
        if host.superview !== controlView { controlView.addSubview(host) }
        host.frame = cellFrame
    }

    override func wantsToTrackMouse() -> Bool { false }

    /// Removes the hosted block when its attachment has been deleted from the text.
    func removeHostedView() {
        host?.removeFromSuperview()
    }
}
