import FermataCore
import Foundation
import Testing
@testable import Fermata

struct WeekLayoutTests {
    private func week(_ model: AppModel) -> [DayColumn] {
        WeekLayout.columns(for: CalendarNavigation(anchor: model.now).range(model.calendar), model: model)
    }

    @Test func theMocksWeek() throws {
        let model = try fixtureModel()
        let days = week(model)
        #expect(days.count == 7)
        #expect(days[0].isToday)
        #expect(!days[1].isToday)
        #expect(days.map(\.isWeekend) == [false, false, false, false, false, true, true])
        #expect(days[0].events.count == 5)
        #expect(days[0].nowOffset == 590)
        #expect(days[1].nowOffset == nil)

        let q1 = try #require(days[3].events.first { $0.title == "Q1 roadmap review" })
        #expect(q1.style == .invite)
        #expect(q1.slot == OverlapSlot(column: 0, columnCount: 2))
        let luka = try #require(days[3].events.first { $0.title == "1:1 Luka" })
        #expect(luka.style == .calendar(colorHex: "#3B6FE0"))
        #expect(luka.slot == OverlapSlot(column: 1, columnCount: 2))

        #expect(days[4].allDayTitles == ["Planning doc due"])
        #expect(days[5].events.count == 1)
        #expect(days[5].events.first?.title == "Saturday hike?")
        #expect(days[5].events.first?.style == .suggestion)
        #expect(days[5].events.first?.timeLabel == "08:00 – 12:00 · suggested from mail")

        let migration = try #require(days[1].events.first { $0.title == "Server migration window" })
        #expect(migration.start == model.at("2026-12-01 22:00"))
        #expect(migration.end == model.at("2026-12-01 23:00"))
    }

    @Test func hiddenCalendarsLeaveTheGrid() throws {
        let model = try fixtureModel()
        let home = try #require(model.calendars.firstIndex { $0.name == "Home" })
        model.calendars[home].isVisible = false
        let titles = week(model).flatMap(\.events).map(\.title)
        for title in ["Lunch with Maja", "Climbing gym", "Lunch with Hana"] {
            #expect(!titles.contains(title), "\(title)")
        }
        #expect(titles.contains("Design review"))
    }
}
