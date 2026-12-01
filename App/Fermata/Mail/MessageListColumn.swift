import FermataCore
import SwiftUI

/// The list column: title, search, filter chips and the AppKit list (Main.dc.html, messages section).
struct MessageListColumn: View {
    @Environment(AppModel.self) private var model
    let selection: MailboxSelection
    @Binding var filter: MessageFilter
    @State private var search = ""

    var body: some View {
        @Bindable var navigator = model.navigator
        let rows = MessageListModel.rows(selection, filter: filter, model: model)
        VStack(spacing: 0) {
            PaneHeader {
                VStack(alignment: .leading, spacing: 0) {
                    Text(title).font(Theme.paneTitle)
                    Text(subtitle).font(Theme.label).foregroundStyle(Theme.secondary)
                }
                Spacer()
                Button {} label: {
                    Image(systemName: "line.3.horizontal.decrease")
                        .font(.system(size: 14))
                        .foregroundStyle(Theme.toolbarIcon)
                        .frame(width: 28, height: 28)
                }
                .buttonStyle(.plain)
                .help("Sort and filter")
            }
            .padding(.leading, 18)
            .padding(.trailing, 14)

            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass").font(.system(size: 12)).foregroundStyle(Theme.secondary)
                    TextField("Search mail and events", text: $search)
                        .textFieldStyle(.plain)
                        .font(Theme.body)
                    Text("⌘K").font(Theme.label).foregroundStyle(Theme.secondary)
                }
                .padding(.horizontal, 8)
                .frame(height: 28)
                .background(Theme.field, in: RoundedRectangle(cornerRadius: 7))

                HStack(spacing: 6) {
                    ForEach(MessageFilter.allCases, id: \.self) { option in
                        FilterChip(title: option.title, isOn: filter == option) { filter = option }
                    }
                }
            }
            .padding(.horizontal, 12)
            .padding(.bottom, 8)

            MessageList(rows: rows, selection: $navigator.selectedMessageID)
                .padding(.horizontal, 8)
                .padding(.bottom, 12)
        }
    }

    private var title: String {
        switch selection {
        case .allInboxes: "All Inboxes"
        case .today: "Today"
        case .flagged: "Flagged"
        case .snoozed: "Snoozed"
        case .drafts: "Drafts"
        case .sent: "Sent"
        case .account(let id): model.account(id)?.displayName ?? "Inbox"
        }
    }

    private var subtitle: String {
        let counts = SidebarCounts(model: model)
        switch selection {
        case .allInboxes:
            return "\(counts.allInboxesUnread) unread across \(model.accounts.count) accounts"
        case .account(let id):
            return "\(counts.unreadByAccount[id] ?? 0) unread"
        default:
            let count = MessageListModel.rows(selection, filter: .all, model: model).filter {
                if case .message = $0 { return true }
                return false
            }.count
            return count == 1 ? "1 message" : "\(count) messages"
        }
    }
}

/// A 24 pt capsule chip: dark when on (Main.dc.html filters, Subscriptions filters).
struct FilterChip: View {
    let title: String
    let isOn: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 12, weight: isOn ? .semibold : .regular))
                .foregroundStyle(isOn ? .white : Theme.text)
                .padding(.horizontal, 10)
                .frame(height: 24)
                .background(isOn ? Theme.text : Theme.field, in: Capsule())
        }
        .buttonStyle(.plain)
    }
}
