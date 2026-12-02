import FermataCore
import Foundation
import Testing
@testable import Fermata
@testable import FermataScreens

/// Task 2.4: the Snooze menu's times, from the fixture's Monday morning.
struct SnoozeTimesTests {
    @Test func optionsFollowTheCalendar() throws {
        let model = try fixtureModel()
        let calendar = model.calendar
        let options = SnoozeTimes.options(now: model.now, calendar: calendar)

        #expect(options.map(\.title) == ["Later Today", "Tomorrow", "This Weekend", "Next Week"])
        #expect(options[0].date == model.now.addingTimeInterval(3 * 3_600))
        func parts(_ date: Date) -> [Int] {
            let c = calendar.dateComponents([.weekday, .hour, .minute], from: date)
            return [c.weekday ?? 0, c.hour ?? 0, c.minute ?? 0]
        }
        // Gregorian weekdays: 1 is Sunday, 2 Monday, 3 Tuesday, 7 Saturday.
        #expect(parts(options[1].date) == [3, 8, 0])
        #expect(parts(options[2].date) == [7, 8, 0])
        #expect(parts(options[3].date) == [2, 8, 0])
        #expect(options[3].date > model.now.addingTimeInterval(6 * 86_400))
    }
}
