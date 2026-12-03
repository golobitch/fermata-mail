import AppKit
import FermataCore
import SwiftUI
import Testing
@testable import Fermata
@testable import FermataScreens

/// The owner's Done-when review (2026-12-01): at the 1100 x 700 minimum nothing overflows,
/// and the list columns keep their width while the pane beside them gives way (RF0-5).
struct ShellLayoutTests {
    /// The main window's minimum content size, less the 220 pt sidebar and its 1 pt border.
    private let screenWidth: CGFloat = 1100 - 221
    private let minimumHeight: CGFloat = 700

    /// A field that keeps room for several lines is as tall as AppKit sets them: the notes in
    /// the event inspector three lines of 13 pt, the quick reply two of 14 pt. SwiftUI's
    /// `lineLimit(_:reservesSpace:)` sometimes gave the notes 51 pt (DM2 review).
    @Test func multilineFieldsAreAsTallAsTheirLines() {
        #expect(Theme.lines(3, ofSize: 13) == 48)
        #expect(Theme.lines(2, ofSize: 14) == 34)
    }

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

    @Test func mailListKeepsItsWidthInTheNarrowestWindow() throws {
        let model = try fixtureModel()
        let host = hosted(MailScreen().environment(model))
        let list = try #require(descendants(of: host).compactMap { $0 as? NSScrollView }.first { $0.documentView is NSTableView })
        // The column's 330 pt, less the list's 8 pt inset on each side (layout rounds to the pixel).
        #expect(abs(list.frame.width - (330 - 2 * 8)) < 0.5)
    }

    /// Needs approval lays its queue out with the same two frames as Mail's list.
    @Test func listColumnKeepsItsWidthBesideAPane() throws {
        let host = hosted(HStack(spacing: 0) {
            ColumnProbe().listColumn()
            Rectangle().frame(width: 1)
            ColumnProbe().detailColumn()
            Rectangle().frame(width: 1)
            ColumnProbe().frame(width: Theme.railWidth)
        })
        let widths = descendants(of: host)
            .filter { $0 is ColumnProbe.Probe }
            .map { $0.convert($0.bounds, to: host) }
            .sorted { $0.minX < $1.minX }
            .map(\.width)
        #expect(widths == [330, screenWidth - 330 - 2 - Theme.railWidth, Theme.railWidth])
    }

    /// Settings › Appearance (Appearance.dc.html, spec section 13): the Theme's three cards, with
    /// the mock's names and lines and the note under them, above the Mail layout. SwiftUI builds no
    /// accessibility tree in a headless test, so the order is read from the sections the pane draws
    /// in turn, and the snapshots show it drawn.
    @Test func themeCardsAboveMailLayout() {
        #expect(AppearanceSettings.PaneSection.allCases.map(\.title) == ["Theme", "Mail layout"])
        #expect(AppTheme.allCases.map(\.title) == ["System", "Light", "Dark"])
        #expect(AppTheme.allCases.map(\.summary) == ["Follows your Mac, and changes with it.", "Always light.", "Always dark."])
        #expect(AppTheme.settingsNote == "In dark, emails that set no colours of their own are darkened, and designed emails keep "
            + "theirs. Any email can be switched to its original colours from the message.")
    }

    /// The height a view settles at when offered the window's minimum height.
    private func height(of view: some View, width: CGFloat) -> CGFloat {
        NSHostingController(rootView: view).sizeThatFits(in: CGSize(width: width, height: minimumHeight)).height
    }

    /// A screen laid out in an offscreen window at the narrowest width the main window allows.
    private func hosted(_ view: some View) -> NSView {
        let frame = NSRect(x: 0, y: 0, width: screenWidth, height: minimumHeight)
        let window = NSWindow(contentRect: frame, styleMask: [.borderless], backing: .buffered, defer: false)
        let host = NSHostingView(rootView: view)
        window.contentView = host
        host.frame = frame
        host.layoutSubtreeIfNeeded()
        return host
    }

    private func descendants(of view: NSView) -> [NSView] {
        view.subviews.flatMap { [$0] + descendants(of: $0) }
    }
}

/// An AppKit view standing in for a column's content, so the column's width can be read.
private struct ColumnProbe: NSViewRepresentable {
    final class Probe: NSView {}
    func makeNSView(context: Context) -> Probe { Probe() }
    func updateNSView(_ nsView: Probe, context: Context) {}
}
