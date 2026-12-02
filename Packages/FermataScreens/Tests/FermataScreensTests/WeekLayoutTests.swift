import FermataCore
import Foundation
import Testing
@testable import FermataScreens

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

    /// Final review #4: blocks sit at clock time, so a 09:00 event on the day the clocks go
    /// forward in Ljubljana (28 March 2027, a 23-hour day) still starts at minute 540.
    @Test func blocksSitAtClockTimeOnADaylightSavingDay() throws {
        let model = try fixtureModel()
        let work = try #require(model.calendars.first { $0.name == "Work" })
        let start = model.at("2027-03-28 09:00")
        model.events.append(Event(id: UUID(), calendarID: work.id, title: "Spring forward", start: start,
                                  end: model.at("2027-03-28 10:00"), isAllDay: false, modifiedAt: start))
        let days = WeekLayout.columns(for: CalendarNavigation(anchor: start).range(model.calendar), model: model)
        let sunday = try #require(days.first { model.calendar.isDate($0.date, inSameDayAs: start) })
        let event = try #require(sunday.events.first { $0.title == "Spring forward" })
        #expect(event.startMinute == 540)
        #expect(event.endMinute == 600)
    }

    @Test func anEventCrossingMidnightIsClippedToEachDay() throws {
        let model = try fixtureModel()
        let work = try #require(model.calendars.first { $0.name == "Work" })
        let start = model.at("2026-12-02 23:00")
        model.events.append(Event(id: UUID(), calendarID: work.id, title: "Late deploy", start: start,
                                  end: model.at("2026-12-03 01:00"), isAllDay: false, modifiedAt: start))
        let days = week(model)
        let wednesday = try #require(days[2].events.first { $0.title == "Late deploy" })
        #expect(wednesday.startMinute == 1380)
        #expect(wednesday.endMinute == 1440)
        let thursday = try #require(days[3].events.first { $0.title == "Late deploy" })
        #expect(thursday.startMinute == 0)
        #expect(thursday.endMinute == 60)
    }
}
