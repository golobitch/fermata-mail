import AppKit
import Testing
@testable import Fermata
@testable import FermataScreens

/// Final review #3: the hosted free-times block follows its attachment through layout,
/// not only when the attachment's cell happens to draw.
struct FreeTimesPlacementTests {
    @Test func theBlockFollowsItsAttachment() throws {
        let model = try fixtureModel()
        let compose = ComposeModel(draftID: model.screens.composeDraftID, model: model)
        let coordinator = ComposeEditor.Coordinator()
        let textView = ComposeEditor.makeTextView(compose: compose, coordinator: coordinator)
        textView.frame = NSRect(x: 0, y: 0, width: 720, height: 2000)
        let layout = try #require(textView.layoutManager)
        let container = try #require(textView.textContainer)
        layout.ensureLayout(for: container)

        let attachment = try #require(coordinator.attachments.first)
        let host = try #require(attachment.cell.host)
        #expect(host.superview === textView)
        let before = host.frame
        #expect(before.height > 100)
        #expect(abs(before.minY - attachmentRect(attachment, in: textView).minY) < 1)

        let lines = NSAttributedString(string: String(repeating: "\n", count: 20), attributes: ComposeEditor.bodyAttributes)
        textView.textStorage?.insert(lines, at: 0)
        layout.ensureLayout(for: container)
        #expect(host.frame.minY > before.minY + 200)
        #expect(abs(host.frame.minY - attachmentRect(attachment, in: textView).minY) < 1)
    }

    /// Where layout put the attachment's glyph, in the text view's coordinates.
    private func attachmentRect(_ attachment: FreeTimesAttachment, in textView: NSTextView) -> NSRect {
        guard let storage = textView.textStorage, let layout = textView.layoutManager, let container = textView.textContainer else {
            return .zero
        }
        var location = NSNotFound
        storage.enumerateAttribute(.attachment, in: NSRange(location: 0, length: storage.length)) { value, range, stop in
            if (value as AnyObject) === attachment { location = range.location; stop.pointee = true }
        }
        guard location != NSNotFound else { return .zero }
        let glyphs = layout.glyphRange(forCharacterRange: NSRange(location: location, length: 1), actualCharacterRange: nil)
        let origin = textView.textContainerOrigin
        return layout.boundingRect(forGlyphRange: glyphs, in: container).offsetBy(dx: origin.x, dy: origin.y)
    }
}
