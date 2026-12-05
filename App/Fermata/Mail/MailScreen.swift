import FermataScreens
import SwiftUI

/// The Mail screen in the layout chosen in Settings › Appearance (spec section 6). Split:
/// message list | reading pane | Today rail (Main.dc.html). List only: the list across the
/// window | Today rail (MainCompact.dc.html), an opened message in the list's place.
struct MailScreen: View {
    @Environment(AppModel.self) private var model
    @State private var filter: MessageFilter = .all
    @State private var cache = MessageListCache()

    var body: some View {
        let selection: MailboxSelection = {
            if case .mail(let selection) = model.navigator.screen { return selection }
            return .allInboxes
        }()
        HStack(spacing: 0) {
            switch model.mailLayout {
            case .split:
                MessageListColumn(selection: selection, filter: $filter, cache: cache)
                    .listColumn()
                Rectangle().fill(Theme.hairline).frame(width: 1)
                ReadingPaneContainer()
                    .detailColumn()
            case .list:
                ListOnlyColumn(selection: selection, filter: $filter, cache: cache)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            Rectangle().fill(Theme.hairline).frame(width: 1)
            TodayRail(rail: TodayRailModel(model: model))
        }
    }
}

/// List only: the list, or the opened message in its place at the full width. The list stays
/// underneath, hidden, so going back finds its selection and scroll position as they were.
private struct ListOnlyColumn: View {
    @Environment(AppModel.self) private var model
    let selection: MailboxSelection
    @Binding var filter: MessageFilter
    let cache: MessageListCache

    var body: some View {
        let navigator = model.navigator
        let isOpen = navigator.isMessageOpen && navigator.selectedMessageID != nil
        ZStack {
            MessageListColumn(selection: selection, filter: $filter, cache: cache, layout: .list)
                .opacity(isOpen ? 0 : 1)
                .allowsHitTesting(!isOpen)
                .accessibilityHidden(isOpen)
            if isOpen {
                ReadingPaneContainer(back: .init(title: MessageListColumn.title(for: selection, model: model)) {
                    navigator.closeMessage()
                })
                .background(Theme.content)
            }
        }
    }
}

/// A screen that only shows its name; tasks 0.5 to 0.8 replace each one.
struct PlaceholderScreen: View {
    let title: String

    var body: some View {
        VStack(spacing: 0) {
            PaneHeader { Text(title).font(Theme.paneTitle) }
                .padding(.horizontal, 18)
            Rectangle().fill(Theme.hairline).frame(height: 1)
            Spacer()
        }
    }
}

/// Reads the selection, so only the reading pane (not the list) redraws when it changes.
private struct ReadingPaneContainer: View {
    @Environment(AppModel.self) private var model
    /// Whether "Show original" is offered depends on it (DM6).
    @Environment(\.colorScheme) private var colorScheme
    /// List only: the way back to the list.
    var back: ReadingPane.Back? = nil

    var body: some View {
        Group {
            if let id = model.navigator.selectedMessageID,
                let pane = ReadingPaneModel(messageID: id, model: model, appearance: Appearance(colorScheme)) {
                ReadingPane(pane: pane, back: back).id(id)
                    .task(id: id) {
                        MailActions(model: model).markShown(id)
                        if pane.body == .loading { model.requestBody(id) }
                    }
            } else {
                Text("No message selected").font(Theme.body).foregroundStyle(Theme.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        // Summaries: leaving the thread, for another or for none, stops a summary being made
        // (plan, Q6). The container outlives each message's pane, so its reports come in order.
        .onChange(of: model.navigator.selectedMessageID, initial: true) { _, id in model.summaries?.shown(id) }
        .onDisappear { model.summaries?.shown(nil) }
    }
}
