import AppKit
import FermataCore
import FermataFixtures
import Foundation
import Testing
@testable import Fermata
@testable import FermataScreens

/// Task 2.0c: in store mode, Today and the date labels move on at midnight without a relaunch.
struct DayClockTests {
    /// Records each tick, with the date the clock was given.
    final class Ticks {
        var dates: [Date] = []
    }

    static let instant = Date(timeIntervalSince1970: 1_796_100_000)

    @Test func dayChangeMovesNow() {
        let center = NotificationCenter()
        let ticks = Ticks()
        let clock = DayClock(center: center, workspaceCenter: NotificationCenter(), currentDate: { Self.instant }) { ticks.dates.append($0) }

        center.post(name: .NSCalendarDayChanged, object: nil)

        #expect(ticks.dates == [Self.instant])
        withExtendedLifetime(clock) {}
    }

    @Test func wakeMovesNow() {
        let workspace = NotificationCenter()
        let ticks = Ticks()
        let clock = DayClock(center: NotificationCenter(), workspaceCenter: workspace, currentDate: { Self.instant }) { ticks.dates.append($0) }

        workspace.post(name: NSWorkspace.didWakeNotification, object: nil)

        #expect(ticks.dates == [Self.instant])
        withExtendedLifetime(clock) {}
    }

    @Test func todayFollowsTheClock() throws {
        let fixtures = try FixtureSet.load()
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = fixtures.timeZone
        let lateEvening = try #require(calendar.date(from: DateComponents(year: 2026, month: 12, day: 1, hour: 23, minute: 59)))
        let morning = try #require(calendar.date(from: DateComponents(year: 2026, month: 12, day: 1, hour: 9)))
        let pastMidnight = try #require(calendar.date(from: DateComponents(year: 2026, month: 12, day: 2, hour: 0, minute: 1)))
        let model = AppModel(fixtures: fixtures, now: lateEvening)
        var newest = try #require(model.messages.first { !model.mailboxIDs(role: .inbox).isDisjoint(with: $0.mailboxIDs) })
        newest.date = morning
        model.messages = model.messages.map { $0.id == newest.id ? newest : $0 }
        let cache = MessageListCache()

        #expect(cache.rows(.allInboxes, filter: .all, model: model).rows.first == .group("Today"))

        model.now = pastMidnight

        #expect(cache.rows(.allInboxes, filter: .all, model: model).rows.first == .group("Yesterday"))
        #expect(TodayRailModel(model: model).dateLabel == "Wed 2 Dec")
    }
}
