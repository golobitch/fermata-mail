import AppKit
import FermataScreens

/// A message row: draws its selection as a rounded accent fill, as the mock does (8 pt in
/// Split, 7 in List only), and keeps the accent when the window is not key. Next to another
/// selected row the touching corners are square, so a run of selected rows reads as one block.
final class MessageRowView: NSTableRowView {
    var cornerRadius: CGFloat = 8

    override var isEmphasized: Bool {
        get { true }
        set {}
    }

    override func drawSelection(in dirtyRect: NSRect) {
        guard selectionHighlightStyle != .none else { return }
        NSColor.palette(.accent).setFill()
        NSBezierPath(roundedRect: bounds, xRadius: cornerRadius, yRadius: cornerRadius).fill()
        let strip = min(cornerRadius, bounds.height / 2)
        let top = isFlipped ? bounds.minY : bounds.maxY - strip
        let bottom = isFlipped ? bounds.maxY - strip : bounds.minY
        if isPreviousRowSelected { NSRect(x: bounds.minX, y: top, width: bounds.width, height: strip).fill() }
        if isNextRowSelected { NSRect(x: bounds.minX, y: bottom, width: bounds.width, height: strip).fill() }
    }

    override func drawBackground(in dirtyRect: NSRect) {}
}
