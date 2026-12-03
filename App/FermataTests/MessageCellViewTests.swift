import AppKit
import Testing
@testable import Fermata
@testable import FermataScreens

/// Final review #2: a read message's sender must drop back to medium when its row is deselected.
struct MessageCellViewTests {
    private func weight(_ font: NSFont?) -> Int {
        NSFontManager.shared.weight(of: font ?? .systemFont(ofSize: 13))
    }

    @Test func senderWeightFollowsSelectionAndUnreadState() throws {
        let rows = MessageListModel.rows(.allInboxes, filter: .all, model: try fixtureModel())
        let items = rows.compactMap { row -> MessageRowItem? in
            if case .message(let item) = row { return item }
            return nil
        }
        let read = try #require(items.first { !$0.isUnread })
        let unread = try #require(items.first { $0.isUnread })
        let medium = weight(.systemFont(ofSize: 13, weight: .medium))
        let bold = weight(.systemFont(ofSize: 13, weight: .bold))

        let cell = MessageCellView()
        cell.configure(read)
        #expect(weight(cell.senderFont) == medium)
        cell.backgroundStyle = .emphasized
        #expect(weight(cell.senderFont) == bold)
        cell.backgroundStyle = .normal
        #expect(weight(cell.senderFont) == medium)

        cell.configure(unread)
        #expect(weight(cell.senderFont) == bold)
    }

    /// List only (MainCompact.dc.html): one 32 pt line, every label in its column.
    @Test func oneLineRowPutsEachLabelInItsColumn() throws {
        let rows = MessageListModel.rows(.allInboxes, filter: .all, model: try fixtureModel())
        let items = rows.compactMap { row -> MessageRowItem? in
            if case .message(let item) = row { return item }
            return nil
        }
        let travel = try #require(items.first { $0.dateChip != nil && $0.fileChip != nil })
        let width: CGFloat = 948
        let cell = MessageCellView(frame: NSRect(x: 0, y: 0, width: width, height: 32))
        cell.configure(travel, layout: .list)
        cell.layout()

        let columns = OneLineColumns(width: width)
        let frames = cell.labelFrames
        let subject = try #require(frames["subject"])
        let snippet = try #require(frames["snippet"])
        let dateChip = try #require(frames["dateChip"])
        let fileChip = try #require(frames["fileChip"])
        #expect(frames["sender"]?.minX == columns.from.x)
        #expect(subject.minX == columns.subject.x)
        #expect(snippet.minX > subject.maxX)
        #expect(fileChip.maxX == columns.subject.maxX)
        #expect(dateChip.maxX < fileChip.minX)
        #expect(frames["account"]?.minX == columns.account.x + 12)
        #expect(frames["time"]?.maxX == columns.date.maxX)
        for (name, frame) in frames {
            #expect(abs(frame.midY - 16) <= 1, "\(name) sits on the line")
        }
    }

    @Test func oneLineSubjectIsSemiboldWhenUnread() throws {
        let rows = MessageListModel.rows(.allInboxes, filter: .all, model: try fixtureModel())
        let items = rows.compactMap { row -> MessageRowItem? in
            if case .message(let item) = row { return item }
            return nil
        }
        let cell = MessageCellView()
        cell.configure(try #require(items.first { $0.isUnread }), layout: .list)
        #expect(weight(cell.subjectFont) == weight(.systemFont(ofSize: 13, weight: .semibold)))
        cell.backgroundStyle = .emphasized
        #expect(weight(cell.senderFont) == weight(.systemFont(ofSize: 13, weight: .bold)))
        cell.configure(try #require(items.first { !$0.isUnread }), layout: .list)
        #expect(weight(cell.subjectFont) == weight(.systemFont(ofSize: 13)))
        #expect(weight(cell.senderFont) == weight(.systemFont(ofSize: 13, weight: .medium)), "selection keeps a read sender at 500")
    }
}
