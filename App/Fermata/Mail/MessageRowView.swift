import AppKit

/// A message row: draws its selection as a rounded accent fill, as the mock does (8 pt in
/// Split, 7 in List only), and keeps the accent when the window is not key.
final class MessageRowView: NSTableRowView {
    var cornerRadius: CGFloat = 8

    override var isEmphasized: Bool {
        get { true }
        set {}
    }

    override func drawSelection(in dirtyRect: NSRect) {
        guard selectionHighlightStyle != .none else { return }
        NSColor(hex: "#0A7C86").setFill()
        NSBezierPath(roundedRect: bounds, xRadius: cornerRadius, yRadius: cornerRadius).fill()
    }

    override func drawBackground(in dirtyRect: NSRect) {}
}
