import FermataCore
import Foundation
import Testing
@testable import Fermata

struct MessageListModelTests {
    private func items(_ rows: [MessageListRow]) -> [MessageRowItem] {
        rows.compactMap { row in
            if case .message(let item) = row { return item }
            return nil
        }
    }

    private func item(_ sender: String, in rows: [MessageListRow]) -> MessageRowItem? {
        items(rows).first { $0.sender == sender }
    }

    @Test func allInboxesGroupsByDayInTheMockOrder() throws {
        let rows = MessageListModel.rows(.allInboxes, filter: .all, model: try fixtureModel())
        let outline = rows.map { row -> String in
            switch row {
            case .group(let title): "[\(title)]"
            case .message(let item): item.sender
            }
        }
        #expect(outline == [
            "[Today]", "Ana Novak", "Luka Zupan", "Hana Kos", "Marko Horvat",
            "[Yesterday]", "Nik Vidmar", "Travel desk", "Design Weekly", "Eva Petek",
        ])
    }

    @Test func rowLabelsAndChips() throws {
        let rows = MessageListModel.rows(.allInboxes, filter: .all, model: try fixtureModel())
        let ana = try #require(item("Ana Novak", in: rows))
        #expect(ana.timeLabel == "09:42")
        #expect(ana.dateChip == "Thu 3 Dec, 14:00")
        #expect(ana.fileChip == nil)
        #expect(ana.accountLabel == "Work")
        #expect(item("Nik Vidmar", in: rows)?.timeLabel == "Sun")
        let travel = try #require(item("Travel desk", in: rows))
        #expect(travel.dateChip == "Sat 12 Dec")
        #expect(travel.fileChip == "tickets.pdf")
        let hana = try #require(item("Hana Kos", in: rows))
        #expect(hana.dateChip == nil)
        #expect(hana.fileChip == "contract-v3.pdf")
        #expect(hana.isUnread)
    }

    @Test func filtersOnAllInboxes() throws {
        let model = try fixtureModel()
        #expect(items(MessageListModel.rows(.allInboxes, filter: .unread, model: model)).count == 3)
        #expect(items(MessageListModel.rows(.allInboxes, filter: .hasDate, model: model)).count == 4)
        #expect(items(MessageListModel.rows(.allInboxes, filter: .attachments, model: model)).count == 3)
    }

    @Test func mailboxSelections() throws {
        let model = try fixtureModel()
        let personal = items(MessageListModel.rows(.account(FixtureIDs.personal), filter: .all, model: model))
        #expect(personal.map(\.sender) == ["Marko Horvat", "Travel desk"])
        #expect(items(MessageListModel.rows(.today, filter: .all, model: model)).count == 4)
        #expect(items(MessageListModel.rows(.flagged, filter: .all, model: model)).count == 3)
        #expect(items(MessageListModel.rows(.drafts, filter: .all, model: model)).count == 2)
    }

    /// Task 1.0b: a snooze names its message by account and Message-ID header.
    @Test func snoozedSelectionListsSnoozedMessages() throws {
        let model = try fixtureModel()
        let ana = try #require(model.messages.first { $0.id == FixtureIDs.anaMessage })
        model.snoozes = [Snooze(id: UUID(), accountID: ana.accountID, messageIDHeader: ana.messageIDHeader,
                                until: model.now.addingTimeInterval(3600), modifiedAt: model.now)]
        #expect(items(MessageListModel.rows(.snoozed, filter: .all, model: model)).map(\.id) == [ana.id])
    }

    /// Task 2.4 (answer 2): a snoozed message leaves every inbox view until its time.
    @Test func snoozedMessageLeavesTheInboxUntilDue() throws {
        let model = try fixtureModel()
        let eva = try #require(model.messages.first { $0.from.name == "Eva Petek" })
        model.snoozes = [Snooze(id: UUID(), accountID: eva.accountID, messageIDHeader: eva.messageIDHeader,
                                until: model.now.addingTimeInterval(3600), modifiedAt: model.now)]

        #expect(!items(MessageListModel.rows(.allInboxes, filter: .all, model: model)).contains { $0.id == eva.id })
        #expect(!items(MessageListModel.rows(.account(eva.accountID), filter: .all, model: model)).contains { $0.id == eva.id })
        #expect(items(MessageListModel.rows(.snoozed, filter: .all, model: model)).map(\.id) == [eva.id])
    }

    /// Task 2.4: once due it comes back at the top, under Today, until it is opened.
    @Test func dueSnoozeReturnsToTheTop() throws {
        let model = try fixtureModel()
        let eva = try #require(model.messages.first { $0.from.name == "Eva Petek" })
        model.snoozes = [Snooze(id: UUID(), accountID: eva.accountID, messageIDHeader: eva.messageIDHeader,
                                until: model.now.addingTimeInterval(-60), modifiedAt: model.now)]

        let rows = MessageListModel.rows(.allInboxes, filter: .all, model: model)
        #expect(rows.first == .group("Today"))
        #expect(items(rows).first?.id == eva.id)
        #expect(items(MessageListModel.rows(.snoozed, filter: .all, model: model)).isEmpty)
    }

    @Test func snoozeForAnotherAccountDoesNotMatch() throws {
        let model = try fixtureModel()
        let ana = try #require(model.messages.first { $0.id == FixtureIDs.anaMessage })
        let other = try #require(model.accounts.first { $0.id != ana.accountID })
        model.snoozes = [Snooze(id: UUID(), accountID: other.id, messageIDHeader: ana.messageIDHeader,
                                until: model.now.addingTimeInterval(3600), modifiedAt: model.now)]
        #expect(items(MessageListModel.rows(.snoozed, filter: .all, model: model)).isEmpty)
    }

    /// Task 1.8: the search field narrows the list to the store's matches.
    @Test func searchMatchesNarrowTheList() throws {
        let model = try fixtureModel()
        let rows = MessageListModel.rows(.allInboxes, filter: .all, matching: [FixtureIDs.anaMessage], model: model)
        #expect(items(rows).map(\.id) == [FixtureIDs.anaMessage])
    }

    /// A search reaches every mailbox, so archived mail is found from any view (final review, I6).
    @Test func searchSpansEveryMailbox() throws {
        let model = try fixtureModel()
        let account = try #require(model.accounts.first)
        let archive = Mailbox(id: UUID(), accountID: account.id, name: "Archive", role: .archive, providerID: "Archive", unreadCount: 0)
        model.mailboxes.append(archive)
        let index = try #require(model.messages.firstIndex { $0.id == FixtureIDs.lukaMessage })
        model.messages[index].mailboxIDs = [archive.id]

        let rows = MessageListModel.rows(.allInboxes, filter: .all, matching: [FixtureIDs.lukaMessage], model: model)

        #expect(items(rows).map(\.id) == [FixtureIDs.lukaMessage])
        #expect(!items(MessageListModel.rows(.allInboxes, filter: .all, model: model)).map(\.id).contains(FixtureIDs.lukaMessage),
                "without a search the view is the inboxes")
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

    @Test func emptySearchShowsEverything() throws {
        let model = try fixtureModel()
        let all = MessageListModel.rows(.allInboxes, filter: .all, model: model)
        #expect(MessageListModel.rows(.allInboxes, filter: .all, matching: nil, model: model) == all)
        #expect(items(all).count == 8)
    }

    /// RF0-3: an empty subject, a 200-character subject and a sender with no name.
    @Test func edgeCaseRowsKeepTheirHeight() throws {
        let model = try fixtureModel(syntheticMessageCount: 3)
        let rows = MessageListModel.rows(.account(FixtureIDs.work), filter: .all, model: model)
        let synthetic = items(rows).filter { $0.id.uuidString.hasPrefix("00000004-0000-0000-0001") }
            .sorted { $0.id.uuidString < $1.id.uuidString }
        #expect(synthetic.count == 3)
        #expect(synthetic[0].subject == "(No subject)")
        #expect(synthetic[1].subject.count == 200)
        #expect(synthetic[2].sender == "sender2@synthetic.example")
        for row in synthetic { #expect(MessageListModel.height(of: .message(row)) == 72) }
    }

    @Test func rowHeights() throws {
        let rows = MessageListModel.rows(.allInboxes, filter: .all, model: try fixtureModel())
        #expect(MessageListModel.height(of: .group("Today")) == 28)
        #expect(MessageListModel.height(of: .message(try #require(item("Luka Zupan", in: rows)))) == 72)
        #expect(MessageListModel.height(of: .message(try #require(item("Ana Novak", in: rows)))) == 98)
    }
}
