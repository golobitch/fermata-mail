import FermataCore
import FermataScreens
import SwiftUI

/// The list column: title, search, filter chips and the AppKit list (Main.dc.html, messages
/// section). In List only it spans the window (MainCompact.dc.html): the search field and the
/// actions on the selection move into the header row, and column headings sit over the rows.
struct MessageListColumn: View {
    @Environment(AppModel.self) private var model
    let selection: MailboxSelection
    @Binding var filter: MessageFilter
    let cache: MessageListCache
    var layout: MailLayout = .split
    @State private var search = ""
    @FocusState private var searchFocused: Bool
    /// The store's matches for `search`; `nil` while the field is empty or in fixture mode.
    @State private var matches: Set<Message.ID>?

    var body: some View {
        let built = cache.rows(selection, filter: filter, matching: matches, model: model)
        VStack(spacing: 0) {
            switch layout {
            case .split: splitHeader
            case .list: listHeader
            }
            MessageList(rows: built.rows, version: built.version, navigator: model.navigator, layout: layout,
                        onDelete: { MailActions(model: model).deleteSelection() },
                        onOpen: layout == .list ? { model.navigator.openMessage($0) } : nil,
                        isOpen: layout == .list && model.navigator.isMessageOpen)
                .padding(.horizontal, 8)
                .padding(.top, layout == .list ? 2 : 0)
                .padding(.bottom, 12)
            OutboxNoticeBar()
        }
        .task(id: SearchKey(text: search, revision: model.listRevision)) {
            let text = search.trimmingCharacters(in: .whitespacesAndNewlines)
            matches = text.isEmpty ? nil : model.searcher.map { Set($0(text)) }
        }
    }

    @ViewBuilder private var splitHeader: some View {
        PaneHeader {
            titles
            Spacer()
            sortButton
        }
        .padding(.leading, 18)
        .padding(.trailing, 14)

        VStack(alignment: .leading, spacing: 8) {
            searchField
            filterChips
        }
        .padding(.horizontal, 12)
        .padding(.bottom, 8)
    }

    /// MainCompact.dc.html: title, the actions on the selection, search and sort in one row;
    /// the filters under it; then the column headings.
    @ViewBuilder private var listHeader: some View {
        PaneHeader {
            titles.layoutPriority(1)
            Spacer(minLength: 0)
            HStack(spacing: 4) {
                SelectionActions()
                searchField
                    .frame(minWidth: 140, maxWidth: 260)
                    .padding(.leading, 12)
                sortButton.padding(.leading, 4)
            }
        }
        .padding(.leading, 18)
        .padding(.trailing, 14)

        filterChips
            .padding(.horizontal, 18)
            .padding(.bottom, 10)
            .frame(maxWidth: .infinity, alignment: .leading)

        ColumnHeadings()
    }

    private var titles: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(title).font(Theme.paneTitle).lineLimit(1)
            Text(subtitle).font(Theme.label).foregroundStyle(Theme.secondary).lineLimit(1)
        }
    }

    private var sortButton: some View {
        Button {} label: {
            Image(systemName: "line.3.horizontal.decrease")
                .font(.system(size: 14))
                .foregroundStyle(Theme.toolbarIcon)
                .frame(width: 28, height: 28)
        }
        .buttonStyle(.plain)
        .help("Sort and filter")
    }

    private var searchField: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass").font(.system(size: 12)).foregroundStyle(Theme.secondary)
            TextField("Search mail and events", text: $search)
                .textFieldStyle(.plain)
                .font(Theme.body)
                .focused($searchFocused)
                .onChange(of: model.searchFocusRequests) {
                    // In List only an open message gives the field back first.
                    model.navigator.closeMessage()
                    searchFocused = true
                }
            Text(KeyboardMap.entry("Search")?.display ?? "").font(Theme.label).foregroundStyle(Theme.secondary)
        }
        .padding(.horizontal, 8)
        .frame(height: 28)
        .background(Theme.field, in: RoundedRectangle(cornerRadius: 7))
    }

    private var filterChips: some View {
        HStack(spacing: 6) {
            ForEach(MessageFilter.allCases, id: \.self) { option in
                FilterChip(title: option.title, isOn: filter == option) { filter = option }
            }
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
        case .outbox: "Outbox"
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
                .foregroundStyle(isOn ? Theme.content : Theme.text)
                .padding(.horizontal, 10)
                .frame(height: 24)
                .background(isOn ? Theme.text : Theme.field, in: Capsule())
        }
        .buttonStyle(.plain)
    }
}
