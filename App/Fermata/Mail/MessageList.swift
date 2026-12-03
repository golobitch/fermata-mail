import AppKit
import FermataCore
import FermataScreens
import SwiftUI

/// The message list's table; ⌫ (or forward delete) trashes the selection (final review I9).
/// In List only, Return (or Enter) opens the selected message.
final class MessageTableView: NSTableView {
    var onDelete: (() -> Void)?
    /// Set in List only.
    var onOpen: (() -> Void)?

    override func keyDown(with event: NSEvent) {
        if event.keyCode == 51 || event.keyCode == 117, let onDelete {
            onDelete()
        } else if event.keyCode == 36 || event.keyCode == 76, let onOpen {
            onOpen()
        } else {
            super.keyDown(with: event)
        }
    }
}

/// The message list: a view-based NSTableView behind a SwiftUI wrapper (spec section 3:
/// AppKit for the message list, so it stays smooth at 100,000 rows). Both Mail layouts use it;
/// `layout` decides only how a row is drawn and how tall it is.
struct MessageList: NSViewRepresentable {
    let rows: [MessageListRow]
    /// Changes only when `rows` was rebuilt (MessageListCache); the table reloads only then.
    let version: Int
    let navigator: Navigator
    var layout: MailLayout = .split
    var onDelete: () -> Void = {}
    /// List only: double-click or Return opens a row's message.
    var onOpen: ((Message.ID) -> Void)? = nil
    /// List only: whether a message is open in the list's place. The list stays underneath, so
    /// closing finds its selection and scroll position as they were; it takes the keyboard back.
    var isOpen = false

    func makeCoordinator() -> Coordinator { Coordinator(navigator: navigator) }

    func makeNSView(context: Context) -> NSScrollView {
        let table = MessageTableView()
        table.onDelete = onDelete
        table.target = context.coordinator
        table.doubleAction = #selector(Coordinator.openClickedRow(_:))
        table.headerView = nil
        table.style = .plain
        table.backgroundColor = .white
        table.intercellSpacing = .zero
        table.floatsGroupRows = false
        table.allowsEmptySelection = true
        table.focusRingType = .none
        let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("message"))
        column.resizingMask = .autoresizingMask
        table.addTableColumn(column)
        table.columnAutoresizingStyle = .uniformColumnAutoresizingStyle
        table.dataSource = context.coordinator
        table.delegate = context.coordinator

        let scroll = NSScrollView()
        scroll.documentView = table
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.drawsBackground = false
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        guard let table = scroll.documentView as? MessageTableView else { return }
        let coordinator = context.coordinator
        coordinator.navigator = navigator
        coordinator.onOpen = onOpen
        table.onOpen = onOpen == nil ? nil : { [weak table, weak coordinator] in
            if let table { coordinator?.openSelectedRow(of: table) }
        }
        if coordinator.version != version || coordinator.layout != layout {
            coordinator.layout = layout
            coordinator.load(rows, version: version)
            table.reloadData()
        }
        if coordinator.wasOpen, !isOpen, let window = table.window {
            window.makeFirstResponder(table)
        }
        coordinator.wasOpen = isOpen
        // Reading the selection here makes only this representable depend on it.
        let wanted = navigator.selectedMessageID.flatMap { coordinator.index[$0] }
        if let wanted, table.selectedRow != wanted {
            table.selectRowIndexes(IndexSet(integer: wanted), byExtendingSelection: false)
            table.scrollRowToVisible(wanted)
        } else if wanted == nil, table.selectedRow != -1 {
            table.deselectAll(nil)
        }
    }

    final class Coordinator: NSObject, NSTableViewDataSource, NSTableViewDelegate {
        private(set) var rows: [MessageListRow] = []
        private(set) var version = -1
        /// Row index of each message, so selecting is a lookup, not a scan.
        private(set) var index: [Message.ID: Int] = [:]
        var navigator: Navigator
        var layout: MailLayout = .split
        var onOpen: ((Message.ID) -> Void)?
        var wasOpen = false

        init(navigator: Navigator) { self.navigator = navigator }

        func load(_ rows: [MessageListRow], version: Int) {
            self.rows = rows
            self.version = version
            var index: [Message.ID: Int] = [:]
            index.reserveCapacity(rows.count)
            for (position, row) in rows.enumerated() {
                if case .message(let item) = row { index[item.id] = position }
            }
            self.index = index
        }

        func numberOfRows(in tableView: NSTableView) -> Int { rows.count }

        func tableView(_ tableView: NSTableView, heightOfRow row: Int) -> CGFloat {
            MessageListModel.height(of: rows[row], layout: layout)
        }

        @objc func openClickedRow(_ table: NSTableView) {
            open(row: table.clickedRow)
        }

        func openSelectedRow(of table: NSTableView) {
            open(row: table.selectedRow)
        }

        private func open(row: Int) {
            guard let onOpen, rows.indices.contains(row), case .message(let item) = rows[row] else { return }
            onOpen(item.id)
        }

        func tableView(_ tableView: NSTableView, isGroupRow row: Int) -> Bool {
            if case .group = rows[row] { return true }
            return false
        }

        func tableView(_ tableView: NSTableView, shouldSelectRow row: Int) -> Bool {
            if case .message = rows[row] { return true }
            return false
        }

        func tableView(_ tableView: NSTableView, rowViewForRow row: Int) -> NSTableRowView? {
            if case .group = rows[row] {
                let view = NSTableRowView()
                view.backgroundColor = .white
                return view
            }
            let view = MessageRowView()
            view.cornerRadius = layout == .list ? 7 : 8
            return view
        }

        func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
            switch rows[row] {
            case .group(let title):
                let cell = tableView.makeView(withIdentifier: GroupCellView.identifier, owner: nil) as? GroupCellView ?? GroupCellView()
                cell.configure(title)
                return cell
            case .message(let item):
                let cell = tableView.makeView(withIdentifier: MessageCellView.identifier, owner: nil) as? MessageCellView ?? MessageCellView()
                cell.configure(item, layout: layout)
                return cell
            }
        }

        func tableViewSelectionDidChange(_ notification: Notification) {
            guard let table = notification.object as? NSTableView, table.selectedRow >= 0,
                case .message(let item) = rows[table.selectedRow]
            else { return }
            if navigator.selectedMessageID != item.id { navigator.selectedMessageID = item.id }
        }
    }
}
