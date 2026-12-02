import FermataCore
import Foundation
import Testing
@testable import Fermata
@testable import FermataScreens

/// The message list's rows and its column title together. The rows' own tests are in
/// FermataScreens (MessageListModelTests); the title belongs to the SwiftUI column.
struct MessageListColumnTests {
    private func items(_ rows: [MessageListRow]) -> [MessageRowItem] {
        rows.compactMap { row in
            if case .message(let item) = row { return item }
            return nil
        }
    }

    /// A folder row lists that mailbox's messages, under the folder's name.
    @Test func folderSelectionListsItsMessages() throws {
        let model = try fixtureModel()
        let account = try #require(model.accounts.first)
        let archive = Mailbox(id: UUID(), accountID: account.id, name: "Archive", role: .archive, providerID: "Archive", unreadCount: 0)
        model.mailboxes.append(archive)
        let index = try #require(model.messages.firstIndex { $0.id == FixtureIDs.lukaMessage })
        model.messages[index].mailboxIDs = [archive.id]

        #expect(items(MessageListModel.rows(.folder(archive.id), filter: .all, model: model)).map(\.id) == [FixtureIDs.lukaMessage])
        #expect(MessageListColumn.title(for: .folder(archive.id), model: model) == "Archive")
        #expect(MessageListColumn.title(for: .folder(UUID()), model: model) == "Mailbox", "a folder that has gone")
    }
}
