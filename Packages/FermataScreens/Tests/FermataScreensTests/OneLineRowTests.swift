import FermataCore
import Foundation
import Testing
@testable import FermataScreens

/// List only's one-line rows (MainCompact.dc.html): the same rows as Split, drawn 32 high in
/// columns that the headings share.
struct OneLineRowTests {
    private func items(_ rows: [MessageListRow]) -> [MessageRowItem] {
        rows.compactMap { row in
            if case .message(let item) = row { return item }
            return nil
        }
    }

    /// One list for both layouts: the rows are the same, only their height differs.
    @Test func everyMessageIsOneLineWhateverItsChips() throws {
        let rows = MessageListModel.rows(.allInboxes, filter: .all, model: try fixtureModel())
        let messages = items(rows)
        #expect(messages.contains { $0.hasChips } && messages.contains { !$0.hasChips })
        for item in messages {
            #expect(MessageListModel.height(of: .message(item), layout: .list) == 32)
        }
        #expect(MessageListModel.height(of: .group("Today"), layout: .list) == 28)
    }

    @Test func splitHeightsAreUnchanged() throws {
        let rows = MessageListModel.rows(.allInboxes, filter: .all, model: try fixtureModel())
        for row in rows {
            #expect(MessageListModel.height(of: row, layout: .split) == MessageListModel.height(of: row))
        }
    }

    /// The mock's frame: 1440 less the 220 sidebar and the 256 rail, less the list's 8 pt
    /// inset on each side, leaves a 948 pt row.
    @Test func columnsSitWhereTheMockPutsThem() {
        let columns = OneLineColumns(width: 948)
        #expect(columns.dot == .init(x: 10, width: 8))
        #expect(columns.from == .init(x: 30, width: 190))
        #expect(columns.subject == .init(x: 232, width: 500))
        #expect(columns.account == .init(x: 744, width: 118))
        #expect(columns.date == .init(x: 874, width: 62))
        let rowRight: CGFloat = 948 - 12
        #expect(columns.date.maxX == rowRight, "the 12 pt inset on the right")
    }

    /// The narrowest main window (1100) leaves a 606 pt row; the subject column shrinks, the others keep their width.
    @Test func subjectColumnGivesWayInANarrowWindow() {
        let columns = OneLineColumns(width: 606)
        #expect(columns.from.width == 190)
        #expect(columns.account.width == 118)
        #expect(columns.date.width == 62)
        // The insets (10, 12), the dot, From, Account and Date, and four 12 pt gaps.
        let fixed: CGFloat = 10 + 12 + 8 + 190 + 118 + 62 + 4 * 12
        #expect(columns.subject.width == 606 - fixed)
        #expect(OneLineColumns(width: 100).subject.width == 0, "never negative")
    }

    /// Inside the subject column: the subject at most 60 %, the body text after it, the chips at the end.
    @Test func subjectBodyAndChipsShareTheColumn() {
        let column = OneLineColumns.Span(x: 232, width: 500)

        let plain = OneLineColumns.subjectParts(in: column, subjectWidth: 120, chipWidths: [])
        #expect(plain.subject == .init(x: 232, width: 120))
        #expect(plain.snippet == .init(x: 360, width: 732 - 360))
        #expect(plain.chips.isEmpty)

        let long = OneLineColumns.subjectParts(in: column, subjectWidth: 900, chipWidths: [])
        #expect(long.subject.width == 300, "60 % of the column")

        let chipped = OneLineColumns.subjectParts(in: column, subjectWidth: 120, chipWidths: [110, 90])
        // The file chip ends the column; the date chip sits 8 to its left.
        let expected: [OneLineColumns.Span] = [.init(x: 524, width: 110), .init(x: 642, width: 90)]
        #expect(chipped.chips == expected)
        #expect(chipped.snippet.maxX == chipped.chips[0].x - 8)
    }

    @Test func chipsKeepTheirWidthWhenSpaceRunsShort() {
        let column = OneLineColumns.Span(x: 0, width: 200)
        let parts = OneLineColumns.subjectParts(in: column, subjectWidth: 150, chipWidths: [120])
        #expect(parts.chips == [.init(x: 80, width: 120)])
        #expect(parts.subject == .init(x: 0, width: 72))
        #expect(parts.snippet.width == 0)

        let crowded = OneLineColumns.subjectParts(in: column, subjectWidth: 150, chipWidths: [150, 150])
        #expect(crowded.chips.allSatisfy { $0.x >= 0 && $0.width >= 0 })
        #expect(crowded.subject.width == 0)
    }
}
