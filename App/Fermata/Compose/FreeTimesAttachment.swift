import AppKit
import FermataScreens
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

/// Reserves the block's size in the layout. The editor's coordinator places the hosted block
/// over the attachment after each layout pass (ComposeEditor.Coordinator.placeBlocks).
final class FreeTimesAttachmentCell: NSTextAttachmentCell {
    /// The slots the block offers; the HTML writer reads them (task 2.5a).
    let freeTimes: FreeTimesModel
    private(set) var host: NSView?
    /// The block's height for the last width asked; layout asks often, measuring is costly.
    nonisolated(unsafe) private var measured: (width: CGFloat, height: CGFloat)?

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
        if let measured, measured.width == width {
            return NSRect(x: 0, y: 0, width: width, height: measured.height)
        }
        let freeTimes = freeTimes
        let height = MainActor.assumeIsolated { FreeTimesBlock.height(for: freeTimes, width: width) }
        measured = (width, height)
        return NSRect(x: 0, y: 0, width: width, height: height)
    }

    nonisolated override func cellSize() -> NSSize { NSSize(width: 480, height: 150) }

    /// The hosted block draws itself; the cell draws nothing.
    override func draw(withFrame cellFrame: NSRect, in controlView: NSView?) {}

    /// The SwiftUI block shown over this attachment, created on first use.
    func hostedView() -> NSView {
        if let host { return host }
        let host = NSHostingView(rootView: FreeTimesBlock(freeTimes: freeTimes))
        self.host = host
        return host
    }

    override func wantsToTrackMouse() -> Bool { false }

    /// Removes the hosted block when its attachment has been deleted from the text.
    func removeHostedView() {
        host?.removeFromSuperview()
    }
}
