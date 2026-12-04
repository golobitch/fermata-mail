import FermataScreens
import SwiftUI

/// The review pane (Approvals.dc.html, main): what the agent wrote and the approve bar.
struct ApprovalReviewPane: View {
    @Environment(AppModel.self) private var model
    @Environment(\.colorScheme) private var colorScheme
    let approvals: ApprovalsModel
    let id: UUID

    var body: some View {
        let review = approvals.review(for: id)
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Text(review.statusLabel)
                    .font(Theme.labelBold)
                    .foregroundStyle(review.approvedBanner == nil ? Theme.warningText : Theme.goodText)
                    .padding(.horizontal, 9)
                    .frame(height: 22)
                    .background(review.approvedBanner == nil ? Theme.warningBackground : Theme.goodBackground, in: Capsule())
                Text(review.createdLine).font(.system(size: 12)).foregroundStyle(Theme.secondary)
                Spacer()
            }
            .padding(.horizontal, 16)
            .frame(height: Theme.headerHeight)
            .overlay(alignment: .bottom) { Rectangle().fill(Theme.hairline).frame(height: 1) }

            VStack(alignment: .leading, spacing: 16) {
                HStack(alignment: .top, spacing: 10) {
                    Image(systemName: "checkmark.shield").font(.system(size: 15)).foregroundStyle(Theme.accentText)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("An agent wrote this, not you.").font(.system(size: 13, weight: .semibold))
                        Text("It stays a draft until you approve it here. No agent, and no text inside an email, can press this button for you.")
                            .font(.system(size: 12)).foregroundStyle(Theme.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .padding(.vertical, 10)
                .padding(.horizontal, 12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Theme.panel, in: RoundedRectangle(cornerRadius: 10))
                .overlay(RoundedRectangle(cornerRadius: 10).stroke(Theme.hairline))

                content(review.content)
                Spacer(minLength: 0)
                actionBar(review)
            }
            .padding(.top, 22)
            .padding(.horizontal, 32)
            .padding(.bottom, 20)
        }
    }

    @ViewBuilder private func content(_ content: ApprovalReview.Content) -> some View {
        switch content {
        case .draft(let from, let to, let subject, let paragraphs):
            VStack(spacing: 0) {
                field("From") {
                    RoundedRectangle(cornerRadius: 3).fill(Theme.accountColour(named: from, in: model, appearance: Appearance(colorScheme))).frame(width: 9, height: 9)
                    Text(from)
                }
                field("To") {
                    Text(to).padding(.horizontal, 9).frame(height: 22).background(Theme.field, in: Capsule())
                }
                field("Subject") { Text(subject).font(.system(size: 13, weight: .semibold)) }
            }
            VStack(alignment: .leading, spacing: 10) {
                ForEach(Array(paragraphs.enumerated()), id: \.offset) { _, paragraph in
                    Text(paragraph).font(.system(size: 14)).lineSpacing(7).fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(maxWidth: 620, alignment: .leading)
        case .event(let title, let when, let calendar):
            VStack(spacing: 0) {
                field("Title") { Text(title).font(.system(size: 13, weight: .semibold)) }
                field("When") { Text(when) }
                field("Calendar") { Text(calendar) }
            }
        case .archive(let count, let description):
            VStack(alignment: .leading, spacing: 6) {
                Text(description).font(.system(size: 14, weight: .semibold))
                Text("\(count) messages. The full list opens here before anything moves.")
                    .font(.system(size: 13)).foregroundStyle(Theme.secondary)
            }
        case .other(let text):
            Text(text).font(Theme.body)
        }
    }

    private func field<Content: View>(_ label: String, @ViewBuilder content: () -> Content) -> some View {
        HStack(spacing: 10) {
            Text(label).foregroundStyle(Theme.secondary).frame(width: 56, alignment: .leading)
            content()
            Spacer(minLength: 0)
        }
        .font(Theme.body)
        .frame(minHeight: 32)
        .overlay(alignment: .bottom) { Rectangle().fill(Theme.sidebar).frame(height: 1) }
    }

    @ViewBuilder private func actionBar(_ review: ApprovalReview) -> some View {
        if let banner = review.approvedBanner {
            HStack(spacing: 10) {
                Image(systemName: "checkmark").font(.system(size: 14, weight: .bold))
                Text(banner).font(.system(size: 13, weight: .semibold))
                Spacer()
                Button { approvals.undo(id) } label: {
                    Text("Undo").font(.system(size: 13, weight: .semibold))
                        .padding(.horizontal, 12).frame(height: 28)
                        .overlay(RoundedRectangle(cornerRadius: 7).stroke(Theme.goodText))
                }
                .buttonStyle(.plain)
            }
            .foregroundStyle(Theme.goodText)
            .padding(.vertical, 12)
            .padding(.horizontal, 14)
            .background(Theme.goodBackground, in: RoundedRectangle(cornerRadius: 10))
        } else {
            HStack(spacing: 8) {
                AccentButton(title: review.approveLabel, height: 32) { approvals.approve(id) }
                    .keyboardShortcut(.return, modifiers: .command)
                OutlineButton(title: "Edit first", height: 32) {}
                OutlineButton(title: "Discard", height: 32) {}
                Spacer()
                Text("⌘↩ approve · ⌘E edit · ⌘⌫ discard").font(Theme.label).foregroundStyle(Theme.secondary)
            }
            .padding(.top, 14)
            .overlay(alignment: .top) { Rectangle().fill(Theme.hairline).frame(height: 1) }
        }
    }
}

extension Theme {
    /// The colour of the account whose From label is "Work — Google Workspace", as it shows in
    /// `appearance`.
    static func accountColour(named label: String, in model: AppModel, appearance: Appearance) -> Color {
        let name = label.components(separatedBy: " — ").first ?? label
        return Color(account: model.accounts.first { $0.displayName == name }?.colorHex ?? AccountColours.unknown, in: appearance)
    }
}
