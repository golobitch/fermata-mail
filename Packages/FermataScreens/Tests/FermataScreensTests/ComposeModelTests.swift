import FermataCore
import Testing
@testable import FermataScreens

private func fixtureCompose() throws -> ComposeModel {
    let model = try fixtureModel()
    return ComposeModel(draftID: model.screens.composeDraftID, model: model)
}

struct ComposeModelTests {
    @Test func theFixtureDraft() throws {
        let compose = try fixtureCompose()
        #expect(compose.subject == "Re: Q1 roadmap review")
        #expect(compose.to.map(\.name) == ["Ana Novak", "Luka Zupan"])
        #expect(compose.fromAccountID == FixtureIDs.work)
        #expect(compose.fromOptions.first { $0.id == FixtureIDs.work }?.label == "Work — Google Workspace")
        #expect(compose.paragraphsBefore == [
            "Hi Ana,", "Thursday at 14:00 clashes with my 1:1 with Luka. Any of these would work for both of us:",
        ])
        #expect(compose.paragraphsAfter.count == 2)
        #expect(compose.footerNote == "Draft saved to Work · undo send 10 s")
    }

    @Test func switchingTheAccountUpdatesTheFooter() throws {
        let compose = try fixtureCompose()
        compose.fromAccountID = FixtureIDs.personal
        #expect(compose.footerNote == "Draft saved to Personal · undo send 10 s")
    }
}

struct FreeTimesModelTests {
    @Test func theMocksSlots() throws {
        let freeTimes = try fixtureCompose().freeTimes
        #expect(freeTimes.slots.map(\.day) == ["Thu 3 Dec", "Fri 4 Dec", "Mon 7 Dec", "Mon 7 Dec"])
        #expect(freeTimes.slots.map(\.time) == ["15:00 – 16:00", "11:00 – 12:00", "10:00 – 11:00", "14:00 – 15:00"])
        #expect(freeTimes.slots.map(\.isOffered) == [true, true, true, false])
        #expect(freeTimes.summary == "3 slots offered · checked against 5 calendars")
    }

    @Test func togglingSlots() throws {
        let freeTimes = try fixtureCompose().freeTimes
        freeTimes.toggle(3)
        #expect(freeTimes.summary == "4 slots offered · checked against 5 calendars")
        for id in 0..<4 { freeTimes.toggle(id) }
        #expect(freeTimes.summary == "0 slots offered · checked against 5 calendars")
        freeTimes.toggle(1)
        #expect(freeTimes.summary == "1 slot offered · checked against 5 calendars")
    }
}
