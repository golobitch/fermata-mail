import AppKit

/// A message row: draws its selection as an 8 pt rounded accent fill, as the mock does,
/// and keeps the accent when the window is not key.
final class MessageRowView: NSTableRowView {
    override var isEmphasized: Bool {
        get { true }
        set {}
    }

    override func drawSelection(in dirtyRect: NSRect) {
        guard selectionHighlightStyle != .none else { return }
        NSColor(hex: "#0A7C86").setFill()
        NSBezierPath(roundedRect: bounds, xRadius: 8, yRadius: 8).fill()
    }

    override func drawBackground(in dirtyRect: NSRect) {}
}
