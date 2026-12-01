import SwiftUI

/// The Mail screen: message list | reading pane | Today rail (Main.dc.html).
struct MailScreen: View {
    @Environment(AppModel.self) private var model
    @State private var filter: MessageFilter = .all

    var body: some View {
        let selection: MailboxSelection = {
            if case .mail(let selection) = model.navigator.screen { return selection }
            return .allInboxes
        }()
        HStack(spacing: 0) {
            MessageListColumn(selection: selection, filter: $filter)
                .frame(minWidth: 280, idealWidth: 330, maxWidth: 330)
            Rectangle().fill(Theme.hairline).frame(width: 1)
            Group {
                if let id = model.navigator.selectedMessageID, let pane = ReadingPaneModel(messageID: id, model: model) {
                    ReadingPane(pane: pane).id(id)
                } else {
                    Text("No message selected").font(Theme.body).foregroundStyle(Theme.secondary)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            .frame(minWidth: 280, maxWidth: .infinity)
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
