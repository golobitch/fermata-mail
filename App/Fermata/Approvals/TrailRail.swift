import FermataScreens
import SwiftUI

/// "How this got here" (Approvals.dc.html, aside): the request, the calls, what the agent may do.
struct TrailRail: View {
    let review: ApprovalReview
    let agentName: String

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            PaneHeader { Text("How this got here").font(Theme.paneTitle) }
            VStack(alignment: .leading, spacing: 3) {
                Text("You asked \(agentName)").font(Theme.label).foregroundStyle(Theme.secondary)
                Text("“\(review.request)”").font(Theme.body).fixedSize(horizontal: false, vertical: true)
            }
            .padding(.vertical, 9)
            .padding(.horizontal, 11)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.white, in: RoundedRectangle(cornerRadius: 9))
            .overlay(RoundedRectangle(cornerRadius: 9).stroke(Theme.hairline))

            VStack(alignment: .leading, spacing: 0) {
                ForEach(Array(review.trail.enumerated()), id: \.offset) { _, entry in
                    HStack(alignment: .top, spacing: 9) {
                        Text(entry.time).font(.system(size: 12).monospacedDigit()).foregroundStyle(Theme.secondary).frame(width: 38, alignment: .leading)
                        RoundedRectangle(cornerRadius: 2).fill(entry.isQueueCall ? Theme.accent : Color(hex: "#8E8E96")).frame(width: 3)
                        VStack(alignment: .leading, spacing: 0) {
                            Text(entry.tool).font(.system(size: 12, design: .monospaced))
                            Text(entry.detail).font(Theme.label).foregroundStyle(Theme.secondary)
                        }
                    }
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.vertical, 6)
                    .padding(.horizontal, 2)
                }
            }
            .padding(.top, 14)

            Text("This agent may").font(Theme.labelBold).foregroundStyle(Theme.secondary).padding(.top, 18).padding(.bottom, 6)
            VStack(alignment: .leading, spacing: 6) {
                ForEach(Array(review.rights.enumerated()), id: \.offset) { _, right in
                    HStack(spacing: 8) {
                        Image(systemName: right.allowed ? "checkmark" : "xmark")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundStyle(right.allowed ? Color(hex: "#1F7A4D") : Color(hex: "#B3261E"))
                            .frame(width: 14)
                            .accessibilityLabel(right.allowed ? "Allowed" : "Never allowed")
                        Text(right.label).font(Theme.body)
                    }
                }
            }

            Spacer(minLength: 12)
            LinkButton(link: .agentSettings) {
                Text("Agent settings")
                    .font(.system(size: 13, weight: .semibold))
                    .frame(maxWidth: .infinity, minHeight: 30)
                    .background(.white, in: RoundedRectangle(cornerRadius: 8))
                    .overlay(RoundedRectangle(cornerRadius: 8).stroke(Theme.control))
            }
        }
        .padding(.horizontal, 14)
        .padding(.bottom, 14)
        .frame(width: Theme.railWidth)
        .frame(maxHeight: .infinity, alignment: .top)
        .background(Theme.rail)
    }
}
