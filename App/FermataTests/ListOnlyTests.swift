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
        let row = try #require((visible.location + 2 ..< visible.location + visible.length).first { isMessageRow($0, in: table) })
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

    /// The owner, 2026-12-05: a row highlighted with a click, then scrolled away from, pulled the
    /// list back to it whenever the list was rebuilt (the clock's tick, a sync). The list stays
    /// where it was scrolled, and the row stays highlighted.
    @Test func scrollingAwayFromAHighlightedRowStaysWhenTheListChanges() async throws {
        let model = try fixtureModel(syntheticMessageCount: 300)
        model.mailLayout = .list
        let host = hosted(MailScreen().environment(model))
        let list = try messageList(in: host)
        let table = try #require(list.documentView as? NSTableView)
        let row = try #require(messageRows(in: table).first)
        table.selectRowIndexes(IndexSet(integer: row), byExtendingSelection: false)
        try await settle(host)

        list.contentView.scroll(to: NSPoint(x: 0, y: 2_000))
        list.reflectScrolledClipView(list.contentView)
        let scrolled = list.contentView.bounds.origin
        model.now = model.now.addingTimeInterval(60)
        try await settle(host)

        #expect(list.contentView.bounds.origin == scrolled)
        #expect(table.selectedRowIndexes == IndexSet(integer: row))
    }

    /// A selection made elsewhere (the keyboard, the Today rail) still brings its row into view.
    @Test func aSelectionMadeElsewhereScrollsItsRowIntoView() async throws {
        let model = try fixtureModel(syntheticMessageCount: 300)
        model.mailLayout = .list
        let host = hosted(MailScreen().environment(model))
        let list = try messageList(in: host)
        let table = try #require(list.documentView as? NSTableView)
        let far = try #require(messageRows(in: table).last)
        #expect(!table.rows(in: list.contentView.bounds).contains(far))

        guard case .message(let item) = MessageListModel.rows(.allInboxes, filter: .all, model: model)[far] else {
            Issue.record("the last message row holds no message")
            return
        }
        model.navigator.selectedMessageID = item.id
        try await settle(host)
        #expect(table.selectedRowIndexes == IndexSet(integer: far))
        #expect(table.rows(in: list.contentView.bounds).contains(far))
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

    // MARK: - Several rows selected

    /// List only selects several rows, in list order; switching to Split keeps the first.
    @Test func severalRowsInListOnlyOneInSplit() async throws {
        let model = try fixtureModel()
        model.mailLayout = .list
        let host = hosted(MailScreen().environment(model))
        let table = try #require(try messageList(in: host).documentView as? NSTableView)
        #expect(table.allowsMultipleSelection)

        let rows = messageRows(in: table).prefix(3)
        table.selectRowIndexes(IndexSet(rows), byExtendingSelection: false)
        let ids = model.navigator.selectedMessageIDs
        #expect(ids.count == 3)
        #expect(model.navigator.selectedMessageID == nil)

        model.mailLayout = .split
        try await settle(host)
        let split = try #require(try messageList(in: host).documentView as? NSTableView)
        #expect(!split.allowsMultipleSelection)
        #expect(model.navigator.selectedMessageIDs == [ids[0]])
        #expect(split.selectedRowIndexes.count == 1)
    }

    /// A ⇧-click or ⌘A across a day heading selects the messages, never the heading.
    @Test func dayHeadingsAreNeverSelected() throws {
        let model = try fixtureModel()
        model.mailLayout = .list
        let host = hosted(MailScreen().environment(model))
        let table = try #require(try messageList(in: host).documentView as? NSTableView)

        let all = IndexSet(0..<table.numberOfRows)
        let chosen = try #require(table.delegate?.tableView?(table, selectionIndexesForProposedSelection: all))
        #expect(chosen == IndexSet(messageRows(in: table)))
        #expect(chosen.count < all.count, "the fixtures have day headings")
    }

    /// The header acts on what is selected on screen: a message that leaves the list leaves the selection.
    @Test func aMessageThatLeavesTheListLeavesTheSelection() async throws {
        let model = try fixtureModel()
        model.mailLayout = .list
        let host = hosted(MailScreen().environment(model))
        let table = try #require(try messageList(in: host).documentView as? NSTableView)
        table.selectRowIndexes(IndexSet(messageRows(in: table).prefix(2)), byExtendingSelection: false)
        #expect(model.navigator.selectedMessageIDs.count == 2)

        _ = model.navigator.follow(.mailbox(.sent))
        try await settle(host)
        #expect(model.navigator.selectedMessageIDs.isEmpty)
    }

    /// Return with several selected opens the row the selection last moved to, and selects only it.
    @Test func returnWithSeveralSelectedOpensOne() async throws {
        let model = try fixtureModel()
        model.mailLayout = .list
        let host = hosted(MailScreen().environment(model))
        let table = try #require(try messageList(in: host).documentView as? MessageTableView)
        let rows = messageRows(in: table)
        table.selectRowIndexes(IndexSet(integer: rows[0]), byExtendingSelection: false)
        table.selectRowIndexes(IndexSet(integer: rows[1]), byExtendingSelection: true)
        let chosen = model.navigator.selectedMessageIDs
        #expect(chosen.count == 2)

        let window = try #require(host.window)
        let enter = try #require(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0,
                                                  windowNumber: window.windowNumber, context: nil, characters: "\r",
                                                  charactersIgnoringModifiers: "\r", isARepeat: false, keyCode: 36))
        table.keyDown(with: enter)
        #expect(model.navigator.isMessageOpen)
        #expect(model.navigator.selectedMessageIDs == [chosen[1]])
    }

    /// Selected rows that touch draw as one block: square corners where they meet.
    @Test func touchingSelectedRowsDrawAsOneBlock() throws {
        func corners(previous: Bool, next: Bool) throws -> (top: CGFloat, bottom: CGFloat) {
            let row = MessageRowView(frame: NSRect(x: 0, y: 0, width: 200, height: 32))
            row.cornerRadius = 7
            row.isSelected = true
            row.isPreviousRowSelected = previous
            row.isNextRowSelected = next
            let image = try #require(row.bitmapImageRepForCachingDisplay(in: row.bounds))
            row.cacheDisplay(in: row.bounds, to: image)
            // The image's first pixel row is the top of the view, the last the bottom.
            let alpha = { (y: Int) in image.colorAt(x: 0, y: y)?.alphaComponent ?? 0 }
            return (alpha(0), alpha(image.pixelsHigh - 1))
        }
        let alone = try corners(previous: false, next: false)
        #expect(alone.top < 0.5 && alone.bottom < 0.5, "a lone selected row is rounded")
        let middle = try corners(previous: true, next: true)
        #expect(middle.top > 0.9 && middle.bottom > 0.9, "a row inside a run is square")
        let first = try corners(previous: false, next: true)
        #expect(first.top < 0.5 && first.bottom > 0.9)
    }

    // MARK: - Helpers

    private func isMessageRow(_ row: Int, in table: NSTableView) -> Bool {
        table.delegate?.tableView?(table, selectionIndexesForProposedSelection: IndexSet(integer: row)).isEmpty == false
    }

    private func messageRows(in table: NSTableView) -> [Int] {
        (0..<table.numberOfRows).filter { isMessageRow($0, in: table) }
    }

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
