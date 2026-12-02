import FermataScreens
import SwiftUI

/// Needs approval: queue | review | trail (Approvals.dc.html).
struct ApprovalsScreen: View {
    @Environment(AppModel.self) private var model
    @State private var approvals: ApprovalsModel?

    var body: some View {
        HStack(spacing: 0) {
            if let approvals {
                ApprovalQueueList(approvals: approvals)
                    .listColumn()
                Rectangle().fill(Theme.hairline).frame(width: 1)
                if let id = approvals.selectedID, let item = approvals.items.first(where: { $0.id == id }) {
                    ApprovalReviewPane(approvals: approvals, id: id)
                        .detailColumn()
                    Rectangle().fill(Theme.hairline).frame(width: 1)
                    TrailRail(review: approvals.review(for: id), agentName: item.agentName)
                } else {
                    Text("Nothing waits for approval").font(Theme.body).foregroundStyle(Theme.secondary)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
        }
        .onAppear { if approvals == nil { approvals = ApprovalsModel(model: model) } }
    }
}
