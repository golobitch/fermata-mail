import FermataCore
import Testing
@testable import FermataScreens

struct SweepModelTests {
    private func row(_ name: String, _ sweep: SweepModel) throws -> SubscriptionRowItem {
        try #require(sweep.rows.first { $0.name == name })
    }

    private func id(_ name: String, _ sweep: SweepModel) throws -> ListSubscription.ID {
        try row(name, sweep).id
    }

    @Test func initialStateFromTheFixtures() throws {
        let sweep = SweepModel(model: try fixtureModel())
        #expect(sweep.actionLabel == "Unsubscribe from 4 senders")
        #expect(sweep.canRun)
        #expect(sweep.stats == SweepModel.Stats(senders: 10, mails: 114, neverOpened: 107))
        let webinar = try row("Webinar Central", sweep)
        #expect(webinar.statusLabel == "Asked 27 Nov · day 3 of 10")
        #expect(webinar.tone == .watch)
        let weekly = try row("Design Weekly", sweep)
        #expect(weekly.statusLabel == "You read these")
        #expect(weekly.tone == .good)
        let prize = try row("prize-notice", sweep)
        #expect(prize.secondary == "Failed authentication")
        #expect(prize.howLabel == "Never ask")
        #expect(prize.statusLabel == "Block only")
        #expect(prize.tone == .bad)
        let kavarna = try row("Kavarna Club", sweep)
        #expect(kavarna.howLabel == "Web page")
        #expect(kavarna.statusLabel == "Not automated · open page")
        #expect(try row("Northwind Deals", sweep).openedLabel == "0 of 31")
        #expect(sweep.lastSweep?.title == "Last sweep · 27 Nov")
    }

    @Test func lockedRowsIgnoreToggles() throws {
        let sweep = SweepModel(model: try fixtureModel())
        sweep.toggle(try id("Webinar Central", sweep))
        let webinar = try row("Webinar Central", sweep)
        #expect(!webinar.isSelected)
        #expect(sweep.actionLabel == "Unsubscribe from 4 senders")
    }

    @Test func selectionLabels() throws {
        let sweep = SweepModel(model: try fixtureModel())
        for name in ["Northwind Deals", "Parcelbox Offers", "Fjord Outdoor", "Loop Fitness"] {
            sweep.toggle(try id(name, sweep))
        }
        #expect(!sweep.canRun)
        #expect(sweep.actionLabel == "Select senders to unsubscribe")
        sweep.toggle(try id("Northwind Deals", sweep))
        #expect(sweep.actionLabel == "Unsubscribe from 1 sender")
    }

    @Test func runThenShowBefore() throws {
        let sweep = SweepModel(model: try fixtureModel())
        sweep.run()
        #expect(sweep.hasRun)
        for name in ["Northwind Deals", "Parcelbox Offers", "Fjord Outdoor", "Loop Fitness"] {
            let asked = try row(name, sweep)
            #expect(asked.statusLabel == "Asked today · watching to 10 Dec", "\(name)")
            #expect(asked.tone == .watch)
        }
        #expect(sweep.rows.allSatisfy { $0.isLocked })
        #expect(sweep.doneLabel == "Asked 4 senders. Fermata checks back on 10 Dec.")
        sweep.filter = .beingWatched
        #expect(sweep.rows.count == 5)

        sweep.filter = .mostMail
        sweep.showBefore()
        #expect(!sweep.hasRun)
        #expect(sweep.actionLabel == "Unsubscribe from 4 senders")
        #expect(try row("Northwind Deals", sweep).statusLabel == "Ready")
        #expect(try row("Northwind Deals", sweep).isSelected)
    }

    @Test func filtersAndOrder() throws {
        let sweep = SweepModel(model: try fixtureModel())
        #expect(sweep.rows.first?.name == "Northwind Deals")
        sweep.filter = .neverOpened
        #expect(sweep.rows.count == 7)
        sweep.filter = .stillMailing
        #expect(sweep.rows.map(\.name) == ["ShopNorth"])
    }
}
