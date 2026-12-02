import FermataCore
import FermataScreens
import SwiftUI

/// The list column: title, search, filter chips and the AppKit list (Main.dc.html, messages section).
struct MessageListColumn: View {
    @Environment(AppModel.self) private var model
    let selection: MailboxSelection
    @Binding var filter: MessageFilter
    let cache: MessageListCache
    @State private var search = ""
    @FocusState private var searchFocused: Bool
    /// The store's matches for `search`; `nil` while the field is empty or in fixture mode.
    @State private var matches: Set<Message.ID>?

    var body: some View {
        let built = cache.rows(selection, filter: filter, matching: matches, model: model)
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
                        .focused($searchFocused)
                        .onChange(of: model.searchFocusRequests) { searchFocused = true }
                    Text(KeyboardMap.entry("Search")?.display ?? "").font(Theme.label).foregroundStyle(Theme.secondary)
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

            MessageList(rows: built.rows, version: built.version, navigator: model.navigator,
                        onDelete: { MailActions(model: model).deleteSelection() })
                .padding(.horizontal, 8)
                .padding(.bottom, 12)
            OutboxNoticeBar()
        }
        .task(id: SearchKey(text: search, revision: model.listRevision)) {
            let text = search.trimmingCharacters(in: .whitespacesAndNewlines)
            matches = text.isEmpty ? nil : model.searcher.map { Set($0(text)) }
        }
    }

    /// Search again when the text changes or new mail arrives.
    private struct SearchKey: Hashable {
        let text: String
        let revision: Int
    }

    private var title: String {
        Self.title(for: selection, model: model)
    }

    static func title(for selection: MailboxSelection, model: AppModel) -> String {
        switch selection {
        case .allInboxes: "All Inboxes"
        case .today: "Today"
        case .flagged: "Flagged"
        case .snoozed: "Snoozed"
        case .drafts: "Drafts"
        case .sent: "Sent"
        case .account(let id): model.account(id)?.displayName ?? "Inbox"
        case .folder(let id): model.mailboxes.first { $0.id == id }?.name ?? "Mailbox"
        }
    }

    /// Unread counts come from the mailboxes; other counts from the cached rows.
    private var subtitle: String {
        let inboxes = model.mailboxes.filter { $0.role == .inbox }
        switch selection {
        case .allInboxes:
            return "\(inboxes.reduce(0) { $0 + $1.unreadCount }) unread across \(model.accounts.count) accounts"
        case .account(let id):
            return "\(inboxes.filter { $0.accountID == id }.reduce(0) { $0 + $1.unreadCount }) unread"
        default:
            let count = cache.rows(selection, filter: .all, model: model).rows.filter {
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
