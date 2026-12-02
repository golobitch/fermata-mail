import FermataCore
import Foundation
import Testing
@testable import FermataScreens

/// Task 1.8: the Mail screen reads the store; the screens of later phases keep their fixtures.
struct StoreFeedTests {
    private func snapshot(_ model: AppModel, snoozes: [Snooze] = []) throws -> MailSnapshot {
        let account = Account(id: UUID(), provider: .iCloud, serviceName: "iCloud", displayName: "Personal",
                              address: "you@example.test", colorHex: "#F09A1A", syncsMail: true, syncsCalendar: false)
        var message = try #require(model.messages.first)
        message.accountID = account.id
        return MailSnapshot(accounts: [account], mailboxes: [], threads: [], messages: [message], bodiedMessageIDs: [],
                            attachments: [], snoozes: snoozes)
    }

    @Test func snapshotReplacesMailButKeepsFixtureCalendars() throws {
        let model = try fixtureModel()
        let calendars = model.calendars
        let events = model.events
        let snapshot = try snapshot(model)

        model.apply(snapshot)

        #expect(model.accounts == snapshot.accounts)
        #expect(model.messages == snapshot.messages)
        #expect(model.calendars == calendars)
        #expect(model.events == events)
        #expect(model.account(FixtureIDs.work)?.displayName == "Work", "fixture screens still find their accounts")
        #expect(model.allAccounts.contains { $0.id == FixtureIDs.work }, "the calendar sidebar still groups fixture calendars")
    }

    @Test func snoozesArriveWithTheSnapshot() throws {
        let model = try fixtureModel()
        let snooze = Snooze(id: UUID(), accountID: UUID(), messageIDHeader: "<one@example.test>", until: model.now, modifiedAt: model.now)
        model.apply(try snapshot(model, snoozes: [snooze]))
        #expect(model.snoozes == [snooze])
    }

    @Test func feedDeliversStoreChanges() async throws {
        let model = try fixtureModel()
        let store = MailStore(try AppDatabase.inMemory())
        let feed = StoreFeed(store: store, model: model)
        defer { feed.stop() }
        let account = Account(id: UUID(), provider: .iCloud, serviceName: "iCloud", displayName: "Personal",
                              address: "you@example.test", colorHex: "#F09A1A", syncsMail: true, syncsCalendar: false)
        try store.save(account)

        let deadline = ContinuousClock.now + .seconds(5)
        while model.accounts != [account], ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(20))
        }
        #expect(model.accounts == [account])
    }
}
