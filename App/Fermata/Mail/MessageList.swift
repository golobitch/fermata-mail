import AppKit
import FermataCore
import SwiftUI

/// The message list: a view-based NSTableView behind a SwiftUI wrapper (spec section 3:
/// AppKit for the message list, so it stays smooth at 100,000 rows).
struct MessageList: NSViewRepresentable {
    let rows: [MessageListRow]
    @Binding var selection: Message.ID?

    func makeCoordinator() -> Coordinator { Coordinator(selection: $selection) }

    func makeNSView(context: Context) -> NSScrollView {
        let table = NSTableView()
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
        guard let table = scroll.documentView as? NSTableView else { return }
        let coordinator = context.coordinator
        coordinator.selection = $selection
        if coordinator.rows != rows {
            coordinator.rows = rows
            table.reloadData()
        }
        let wanted = rows.firstIndex { row in
            if case .message(let item) = row { return item.id == selection }
            return false
        }
        if let wanted, table.selectedRow != wanted {
            table.selectRowIndexes(IndexSet(integer: wanted), byExtendingSelection: false)
            table.scrollRowToVisible(wanted)
        } else if wanted == nil, table.selectedRow != -1 {
            table.deselectAll(nil)
        }
    }

    final class Coordinator: NSObject, NSTableViewDataSource, NSTableViewDelegate {
        var rows: [MessageListRow] = []
        var selection: Binding<Message.ID?>

        init(selection: Binding<Message.ID?>) { self.selection = selection }

        func numberOfRows(in tableView: NSTableView) -> Int { rows.count }

        func tableView(_ tableView: NSTableView, heightOfRow row: Int) -> CGFloat {
            MessageListModel.height(of: rows[row])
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
            return MessageRowView()
        }

        func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
            switch rows[row] {
            case .group(let title):
                let cell = tableView.makeView(withIdentifier: GroupCellView.identifier, owner: nil) as? GroupCellView ?? GroupCellView()
                cell.configure(title)
                return cell
            case .message(let item):
                let cell = tableView.makeView(withIdentifier: MessageCellView.identifier, owner: nil) as? MessageCellView ?? MessageCellView()
                cell.configure(item)
                return cell
            }
        }

        func tableViewSelectionDidChange(_ notification: Notification) {
            guard let table = notification.object as? NSTableView, table.selectedRow >= 0,
                case .message(let item) = rows[table.selectedRow]
            else { return }
            if selection.wrappedValue != item.id { selection.wrappedValue = item.id }
        }
    }
}
