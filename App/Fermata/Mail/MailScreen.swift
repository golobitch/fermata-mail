import FermataScreens
import SwiftUI

/// The Mail screen: message list | reading pane | Today rail (Main.dc.html).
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
            MessageListColumn(selection: selection, filter: $filter, cache: cache)
                .listColumn()
            Rectangle().fill(Theme.hairline).frame(width: 1)
            ReadingPaneContainer()
                .detailColumn()
            Rectangle().fill(Theme.hairline).frame(width: 1)
            TodayRail(rail: TodayRailModel(model: model))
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

    var body: some View {
        if let id = model.navigator.selectedMessageID, let pane = ReadingPaneModel(messageID: id, model: model) {
            ReadingPane(pane: pane).id(id)
                .task(id: id) {
                    MailActions(model: model).markShown(id)
                    if pane.body == .loading { model.requestBody(id) }
                }
        } else {
            Text("No message selected").font(Theme.body).foregroundStyle(Theme.secondary)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}
