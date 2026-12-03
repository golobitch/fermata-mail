import AppKit
import FermataCore
import SwiftUI
import Testing
@testable import Fermata
@testable import FermataScreens

/// List only (spec section 6, decided by the owner on 2026-12-03): the one list, drawn one line
/// per message across the window; an opened message takes its place, and going back finds the
/// list as it was.
@MainActor
struct ListOnlyTests {
    /// The main window's minimum content size, less the 220 pt sidebar and its 1 pt border.
    private let screenWidth: CGFloat = 1100 - 221
    private let minimumHeight: CGFloat = 700

    @Test func listFillsTheSpaceBesideTheRail() throws {
        let model = try fixtureModel()
        model.mailLayout = .list
        let host = hosted(MailScreen().environment(model))
        let list = try messageList(in: host)
        // Everything but the 1 pt hairline and the rail, less the list's 8 pt inset on each side.
        #expect(abs(list.frame.width - (screenWidth - 1 - Theme.railWidth - 2 * 8)) < 0.5)
        let table = try #require(list.documentView as? NSTableView)
        let firstMessage = try #require((0..<table.numberOfRows).first { table.rect(ofRow: $0).height != 28 })
        #expect(table.rect(ofRow: firstMessage).height == 32)
    }

    /// Switching in Settings changes the Mail screen at once: same model, new layout.
    @Test func switchingTheLayoutRedrawsTheScreen() async throws {
        let model = try fixtureModel()
        let host = hosted(MailScreen().environment(model))
        #expect(try messageList(in: host).frame.width < 330)

        model.mailLayout = .list
        try await settle(host)
        #expect(try messageList(in: host).frame.width > 500)

        model.mailLayout = .split
        try await settle(host)
        #expect(try messageList(in: host).frame.width < 330)
    }

    @Test func openingAMessageKeepsTheListUnderneath() async throws {
        let model = try fixtureModel(syntheticMessageCount: 300)
        model.mailLayout = .list
        let host = hosted(MailScreen().environment(model))
        let list = try messageList(in: host)
        let table = try #require(list.documentView as? NSTableView)

        // Scroll well down, then pick a message row in view.
        list.contentView.scroll(to: NSPoint(x: 0, y: 2_000))
        list.reflectScrolledClipView(list.contentView)
        let visible = table.rows(in: list.contentView.bounds)
        let row = try #require((visible.location + 2 ..< visible.location + visible.length).first {
            table.delegate?.tableView?(table, shouldSelectRow: $0) == true
        })
        table.selectRowIndexes(IndexSet(integer: row), byExtendingSelection: false)
        let selected = try #require(model.navigator.selectedMessageID)
        let scrolled = list.contentView.bounds.origin

        model.navigator.openMessage(selected)
        try await settle(host)
        #expect(descendants(of: host).contains { $0 === list }, "the list stays in the window, hidden")

        model.navigator.closeMessage()
        try await settle(host)
        let after = try messageList(in: host)
        #expect(after === list)
        #expect(after.contentView.bounds.origin == scrolled)
        #expect(table.selectedRow == row)
        #expect(model.navigator.selectedMessageID == selected)
    }

    /// Double-click and Return open a message row, and only in List only.
    @Test func openingFromTheListNeedsListOnlyAndAMessageRow() throws {
        let model = try fixtureModel()
        var opened: [Message.ID] = []
        let coordinator = MessageList.Coordinator(navigator: model.navigator)
        let rows = MessageListModel.rows(.allInboxes, filter: .all, model: model)
        coordinator.load(rows, version: 1)
        let messageRow = try #require(rows.firstIndex { if case .message = $0 { true } else { false } })
        let table = SelectedTable(row: messageRow)

        coordinator.openSelectedRow(of: table)
        coordinator.openClickedRow(table)
        #expect(opened.isEmpty, "Split has no opened state")

        coordinator.onOpen = { opened.append($0) }
        coordinator.openSelectedRow(of: table)
        coordinator.openClickedRow(table)
        let groupRow = try #require(rows.firstIndex { if case .group = $0 { true } else { false } })
        coordinator.openSelectedRow(of: SelectedTable(row: groupRow))
        coordinator.openClickedRow(SelectedTable(row: -1))
        guard case .message(let item) = rows[messageRow] else { return }
        #expect(opened == [item.id, item.id], "a day heading, or a click below the rows, opens nothing")
    }

    /// Esc is the back button's key, so it works wherever the keyboard is in the window.
    @Test func escapeGoesBackToTheList() async throws {
        let model = try fixtureModel()
        model.mailLayout = .list
        let host = hosted(MailScreen().environment(model))
        model.navigator.openMessage(FixtureIDs.lukaMessage)
        try await settle(host)
        let window = try #require(host.window)

        let escape = try #require(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0,
                                                   windowNumber: window.windowNumber, context: nil, characters: "\u{1B}",
                                                   charactersIgnoringModifiers: "\u{1B}", isARepeat: false, keyCode: 53))
        #expect(window.performKeyEquivalent(with: escape))
        try await settle(host)
        #expect(!model.navigator.isMessageOpen)
        #expect(model.navigator.selectedMessageID == FixtureIDs.lukaMessage)
    }

    // MARK: - Helpers

    /// Windows the tests lay screens out in, kept until the test ends (a view doesn't keep its window).
    private let windows = WindowKeeper()

    /// A screen laid out in an offscreen window at the narrowest width the main window allows.
    private func hosted(_ view: some View) -> NSView {
        let frame = NSRect(x: 0, y: 0, width: screenWidth, height: minimumHeight)
        let window = NSWindow(contentRect: frame, styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        windows.all.append(window)
        let host = NSHostingView(rootView: view)
        window.contentView = host
        host.frame = frame
        host.layoutSubtreeIfNeeded()
        return host
    }

    /// Lets SwiftUI apply a model change, then lays the window out again.
    private func settle(_ host: NSView) async throws {
        for _ in 0..<5 {
            try await Task.sleep(for: .milliseconds(20))
            host.layoutSubtreeIfNeeded()
        }
    }

    private func messageList(in host: NSView) throws -> NSScrollView {
        try #require(descendants(of: host).compactMap { $0 as? NSScrollView }.first { $0.documentView is MessageTableView })
    }

    private func descendants(of view: NSView) -> [NSView] {
        view.subviews.flatMap { [$0] + descendants(of: $0) }
    }
}

private final class WindowKeeper {
    var all: [NSWindow] = []
}

/// A table whose selected and clicked row are fixed, for the coordinator's open paths.
private final class SelectedTable: NSTableView {
    private let row: Int
    init(row: Int) {
        self.row = row
        super.init(frame: .zero)
    }
    required init?(coder: NSCoder) { fatalError("not used") }
    override var selectedRow: Int { row }
    override var clickedRow: Int { row }
}
