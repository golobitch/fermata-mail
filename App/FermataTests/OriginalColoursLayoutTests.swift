import AppKit
import SwiftUI
import Testing
@testable import Fermata
@testable import FermataScreens

/// "Show original" at the mock's widths (DarkMain.dc.html; DM6's review, ruled in DM7). Plain text
/// keeps its 620 pt column on the light page, which grows round it by its padding, so pressing the
/// button moves no line break. The bar is at most 664 pt wide, and its button goes under its line
/// when the line would have less than 220 pt beside it.
@MainActor
struct OriginalColoursLayoutTests {
    @Test func plainTextKeepsItsColumnOnTheLightPage() throws {
        let model = try fixtureModel()
        let pane = try #require(ReadingPaneModel(messageID: FixtureIDs.anaMessage, model: model, appearance: .dark))
        guard case .paragraphs(let ana) = pane.body else {
            Issue.record("Ana's email is plain text")
            return
        }
        // Her email, and then her email four times over as one long paragraph, whose lines a column
        // even 20 pt narrower breaks elsewhere.
        let paragraphs = ana + [Array(repeating: ana.joined(separator: " "), count: 4).joined(separator: " ")]
        let darkened = size(of: PlainTextBody(paragraphs: paragraphs), width: 900)
        let narrower = size(of: PlainTextBody(paragraphs: paragraphs), width: 600)
        try #require(narrower.height > darkened.height, "the text shows a narrower column in its height")

        let original = size(of: PlainTextBody(paragraphs: paragraphs, original: true), width: 900)
        #expect(darkened.width == 620)
        #expect(original.width == 660, "the 620 column with 20 pt either side")
        #expect(original.height == darkened.height + 32, "the same lines, with 16 pt of page above and below")
    }

    @Test func barTakesTheMocksWidthAndWraps() throws {
        let model = try fixtureModel()
        let plainEmail = fixtureID(4, 11)
        model.originalColoursForEmail[plainEmail] = true
        let pane = try #require(ReadingPaneModel(messageID: plainEmail, model: model, appearance: .dark))
        let line = try #require(pane.originalLine)

        let wide = size(of: OriginalColoursBar(pane: pane).environment(model), width: 900)
        #expect(wide.width == 664)
        #expect(wide.height == 38, "one row: the 24 pt button and 7 pt above and below")

        // 300 pt inside the bar's padding: less than 220 for the line, 8 between and the button.
        let lineHeight = size(of: Text(line).font(.system(size: 12)), width: 300).height
        let narrow = size(of: OriginalColoursBar(pane: pane).environment(model), width: 320)
        #expect(narrow.width == 320)
        #expect(narrow.height == 38 + 8 + lineHeight, "the line on a row of its own, and the button under it")
    }

    private func size(of view: some View, width: CGFloat) -> CGSize {
        NSHostingController(rootView: view).sizeThatFits(in: CGSize(width: width, height: 10_000))
    }
}
