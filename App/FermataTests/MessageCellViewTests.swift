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
}
