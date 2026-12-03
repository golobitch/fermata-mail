import FermataCore
import FermataScreens
import SwiftUI

/// List only's header actions (MainCompact.dc.html): Archive, Delete, Snooze and Flag act on
/// every selected row; Reply and Forward need exactly one. Only actions the app has; their own
/// view, so only they redraw when the selection changes, not the list.
struct SelectionActions: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        let actions = MailActions(model: model)
        HStack(spacing: 4) {
            ToolbarIcon(label: "Archive", systemImage: "archivebox") { actions.archiveSelection() }
            ToolbarIcon(label: "Delete", systemImage: "trash") { actions.deleteSelection() }
            SnoozeMenu().frame(width: 32, height: 28)
            ToolbarIcon(label: "Flag", systemImage: "flag") { actions.toggleFlag() }
            Group {
                ToolbarIcon(label: "Reply", systemImage: "arrowshape.turn.up.left") { compose(actions.startReply(all: false)) }
                    .padding(.leading, 10)
                ToolbarIcon(label: "Forward", systemImage: "arrowshape.turn.up.right") { compose(actions.startForward()) }
            }
            .disabled(actions.single == nil)
        }
        .disabled(actions.selection.isEmpty)
    }

    private func compose(_ draftID: Draft.ID?) {
        if let draftID { openWindow(id: WindowID.compose, value: draftID) }
    }
}

/// The headings over List only's rows: From, Subject, Account, Date, in the rows' own columns
/// (`OneLineColumns`), with the list's 8 pt inset and a hairline under them.
struct ColumnHeadings: View {
    var body: some View {
        GeometryReader { proxy in
            let columns = OneLineColumns(width: proxy.size.width)
            ZStack(alignment: .topLeading) {
                heading("From", columns.from)
                heading("Subject", columns.subject)
                heading("Account", columns.account)
                heading("Date", columns.date, alignment: .trailing)
            }
        }
        .frame(height: 15)
        .padding(.bottom, 6)
        .overlay(alignment: .bottom) { Rectangle().fill(Theme.hairline).frame(height: 1) }
        .padding(.horizontal, 8)
        .accessibilityHidden(true)
    }

    private func heading(_ title: String, _ column: OneLineColumns.Span, alignment: Alignment = .leading) -> some View {
        Text(title)
            .font(Theme.labelBold)
            .foregroundStyle(Theme.secondary)
            .lineLimit(1)
            .frame(width: column.width, alignment: alignment)
            .offset(x: column.x)
    }
}
