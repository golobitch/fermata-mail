import Foundation
import Testing
@testable import FermataScreens

struct CalendarNavigationTests {
    @Test func weekTitlesAndSteps() throws {
        let model = try fixtureModel()
        let calendar = model.calendar
        var navigation = CalendarNavigation(anchor: model.now)
        #expect(navigation.title(calendar) == "30 Nov – 6 Dec 2026")
        let range = navigation.range(calendar)
        #expect(range.start == model.at("2026-11-30 00:00"))
        #expect(range.end == model.at("2026-12-07 00:00"))
        navigation.step(1, calendar)
        #expect(navigation.title(calendar) == "7 – 13 Dec 2026")
        navigation.anchor = model.at("2026-12-30 12:00")
        #expect(navigation.title(calendar) == "28 Dec 2026 – 3 Jan 2027")
    }

    @Test func dayMode() throws {
        let model = try fixtureModel()
        var navigation = CalendarNavigation(anchor: model.now)
        navigation.switchMode(.day, model.calendar)
        #expect(navigation.title(model.calendar) == "Monday 30 November 2026")
        navigation.step(-1, model.calendar)
        #expect(navigation.title(model.calendar) == "Sunday 29 November 2026")
    }

    @Test func monthModeOpensOnTheWeeksThursday() throws {
        let model = try fixtureModel()
        var navigation = CalendarNavigation(anchor: model.now)
        navigation.switchMode(.month, model.calendar)
        #expect(navigation.title(model.calendar) == "December 2026")
        navigation.step(1, model.calendar)
        #expect(navigation.title(model.calendar) == "January 2027")
    }

    @Test func todayComesBack() throws {
        let model = try fixtureModel()
        var navigation = CalendarNavigation(anchor: model.now)
        navigation.step(1, model.calendar)
        navigation.step(1, model.calendar)
        navigation.goToToday(model.now)
        #expect(navigation.title(model.calendar) == "30 Nov – 6 Dec 2026")
    }
}

struct MiniMonthTests {
    @Test func decemberAroundTheFirstWeek() throws {
        let model = try fixtureModel()
        let month = MiniMonth(navigation: CalendarNavigation(anchor: model.now), today: model.now, calendar: model.calendar)
        #expect(month.title == "December 2026")
        #expect(month.weekLabel == "Week 49")
        #expect(month.cells.count == 35)
        #expect(month.cells[0] == MiniMonth.Cell(day: 30, isInMonth: false, isToday: true, isInShownWeek: true))
        #expect(month.cells[7].day == 7)
        #expect(!month.cells[7].isInShownWeek)
        #expect(month.cells[31].day == 31)
        #expect(month.cells[34].day == 3)
        #expect(!month.cells[34].isInMonth)
    }
}
