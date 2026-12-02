import Foundation
import Testing
@testable import FermataScreens

struct AppFormatTests {
    @Test func timesAndDaysUseTheFixtureZoneAndBritishEnglish() throws {
        let model = try fixtureModel()
        let calendar = model.calendar
        #expect(AppFormat.time(model.at("2026-11-30 09:42"), calendar) == "09:42")
        #expect(AppFormat.timeRange(model.at("2026-12-03 14:00"), model.at("2026-12-03 15:00"), calendar) == "14:00 – 15:00")
        #expect(AppFormat.shortDay(model.at("2026-12-03 14:00"), calendar) == "Thu 3 Dec")
        #expect(AppFormat.longDay(model.at("2026-12-03 14:00"), calendar) == "Thursday 3 December")
    }

    @Test func relativeLabels() throws {
        let model = try fixtureModel()
        let now = model.now
        let calendar = model.calendar
        #expect(AppFormat.relative(now.addingTimeInterval(-30), now: now, calendar) == "just now")
        #expect(AppFormat.relative(model.at("2026-11-30 09:47"), now: now, calendar) == "3 min ago")
        #expect(AppFormat.relative(model.at("2026-11-30 08:12"), now: now, calendar) == "08:12")
        #expect(AppFormat.relative(model.at("2026-11-29 17:20"), now: now, calendar) == "Yesterday")
        #expect(AppFormat.relative(model.at("2026-11-26 10:00"), now: now, calendar) == "Thu 26 Nov")
    }

    @Test func countdowns() {
        let start = Date(timeIntervalSince1970: 0)
        #expect(AppFormat.countdown(from: start, to: start.addingTimeInterval(70 * 60)) == "1 h 10 min")
        #expect(AppFormat.countdown(from: start, to: start.addingTimeInterval(25 * 60)) == "25 min")
        #expect(AppFormat.countdown(from: start, to: start.addingTimeInterval(120 * 60)) == "2 h")
    }
}
