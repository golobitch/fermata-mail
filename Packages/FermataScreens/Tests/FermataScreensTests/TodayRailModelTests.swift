import FermataCore
import Testing
@testable import FermataScreens

struct TodayRailModelTests {
    @Test func theMocksMonday() throws {
        let rail = TodayRailModel(model: try fixtureModel())
        #expect(rail.dateLabel == "Mon 30 Nov")
        let next = try #require(rail.nextUp)
        #expect(next.countdown == "Next up in 1 h 10 min")
        #expect(next.title == "Design review")
        #expect(next.detail == "11:00 – 12:00 · Room Soča")
        #expect(rail.agenda.map(\.title) == ["Standup", "Design review", "Lunch with Maja", "Pricing sync", "Climbing gym"])
        #expect(rail.agenda.map(\.meta) == ["15 min · Work", "Room Soča · Work", "Personal", "Video · Work", "Personal"])
        #expect(rail.agenda.first?.time == "09:30")
        #expect(rail.found.map(\.title) == ["Saturday hike?", "Server migration window", "Ljubljana → Vienna"])
        #expect(rail.found.map(\.meta) == [
            "Sat 5 Dec, 08:00 · Marko Horvat", "Tue 1 Dec, 22:00 · Nik Vidmar", "Sat 12 Dec · Travel desk",
        ])
    }
}
