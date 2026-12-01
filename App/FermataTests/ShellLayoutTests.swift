import AppKit
import FermataCore
import SwiftUI
import Testing
@testable import Fermata

/// The owner's Done-when review (2026-12-01): at the 1100 x 700 minimum nothing overflows.
struct ShellLayoutTests {
    private let minimumHeight: CGFloat = 700

    @Test func sidebarScrollsWhenAccountsOutgrowTheWindow() throws {
        let model = try fixtureModel()
        for n in 1...5 {
            model.accounts.append(Account(
                id: fixtureID(0x99, n), provider: .standards, serviceName: "Mail \(n)", displayName: "Extra \(n)",
                address: "extra\(n)@example.com", colorHex: "#5E5E63", syncsMail: true, syncsCalendar: false))
        }
        #expect(height(of: MailSidebar().environment(model), width: Theme.sidebarWidth) <= minimumHeight)
    }

    @Test func todayRailScrollsOnABusyDay() throws {
        let model = try fixtureModel()
        let visible = model.calendars.first { $0.isVisible }
        let calendarID = try #require(visible).id
        for n in 0..<16 {
            let start = model.at(String(format: "2026-11-30 %02d:%02d", 10 + n / 2, n % 2 * 30))
            model.events.append(Event(
                id: fixtureID(0x99, 100 + n), calendarID: calendarID, title: "Busy \(n)",
                start: start, end: start.addingTimeInterval(25 * 60), isAllDay: false, modifiedAt: model.now))
        }
        #expect(height(of: TodayRail(rail: TodayRailModel(model: model)).environment(model), width: Theme.railWidth) <= minimumHeight)
    }

    /// The height a view settles at when offered the window's minimum height.
    private func height(of view: some View, width: CGFloat) -> CGFloat {
        NSHostingController(rootView: view).sizeThatFits(in: CGSize(width: width, height: minimumHeight)).height
    }
}

