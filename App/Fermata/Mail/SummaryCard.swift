import FermataCore
import FermataScreens
import SwiftUI

// Summaries in the reading pane (spec section 15; MainSummary.dc.html; plan, calls 10 and 11).
// The model's answer is drawn with `Text(verbatim:)` only: no Markdown is read, no link is
// detected, and nothing in the card can be clicked but its hide button.

/// "Summarise" or "Hide summary": a bordered button after the toolbar's spacer, the lines icon in
/// the accent colour, filled `field` while the card shows. Absent while the thread holds 200
/// unquoted words or fewer.
struct SummariseControl: View {
    @Environment(AppModel.self) private var model
    let messageID: Message.ID

    var body: some View {
        if let summaries = model.summaries, let control = summaries.control(forThreadOf: messageID) {
            Button { summaries.perform(control.action, threadOf: messageID) } label: {
                HStack(spacing: 6) {
                    Image(systemName: "text.alignleft")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(Theme.accentText)
                    Text(verbatim: control.title).font(.system(size: 13, weight: .semibold))
                }
                .padding(.horizontal, 10)
                .frame(height: 28)
                .background(control.isPressed ? Theme.field : Theme.elevated, in: RoundedRectangle(cornerRadius: 7))
                .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(Theme.control))
                .contentShape(RoundedRectangle(cornerRadius: 7))
            }
            .buttonStyle(.plain)
            .disabled(!control.isEnabled)
            .accessibilityAddTraits(control.isPressed ? .isSelected : [])
            .padding(.trailing, 6)
        }
    }
}

/// What shows in the card's place, between the subject and the sender row: the card, the line
/// while it is being made, or the one line saying why it can't be.
struct SummarySlot: View {
    @Environment(AppModel.self) private var model
    let messageID: Message.ID

    var body: some View {
        if let summaries = model.summaries {
            switch summaries.state(forThreadOf: messageID) {
            // 16 pt from the subject and from the sender row, as from the mock's title.
            case .shown(let card):
                SummaryCardView(card: card) { summaries.hide(threadOf: messageID) }.padding(.vertical, 4)
            case .working(let count):
                SummaryStatusLine(text: summaries.lines.working(count)).padding(.vertical, 4)
            case .cannot(let line):
                SummaryStatusLine(text: line).padding(.vertical, 4)
            case .absent, .ready, .hidden:
                EmptyView()
            }
        }
    }
}

/// The card: as wide as the thread's header (the owner, 2026-12-05, in place of the mock's
/// 664 pt), `rail` on a `hairline` edge with 12 pt corners. Its header, a 24 pt button that hides
/// it, the parts beside a 112 pt label column, and the fixed last line.
struct SummaryCardView: View {
    static let labelWidth: CGFloat = 112
    /// The mock sets the parts' 14 pt text 1.45 high.
    static let textLineSpacing = 14 * 1.45 - Theme.lines(1, ofSize: 14)
    let card: SummaryCard
    let hide: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Text(verbatim: card.header)
                    .font(Theme.labelBold)
                    .foregroundStyle(Theme.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Button(action: hide) {
                    Image(systemName: "xmark")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(Theme.secondary)
                        .frame(width: 24, height: 24)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("Hide the summary")
                .accessibilityLabel("Hide the summary")
            }
            Grid(alignment: .topLeading, horizontalSpacing: 12, verticalSpacing: 8) {
                ForEach(Array(card.rows.enumerated()), id: \.offset) { _, row in
                    GridRow {
                        Text(verbatim: row.label)
                            .font(.system(size: 12, weight: .semibold))
                            .padding(.top, 2)
                            .frame(width: Self.labelWidth, alignment: .leading)
                        Text(verbatim: row.text)
                            .font(.system(size: 14))
                            .lineSpacing(Self.textLineSpacing)
                            .fixedSize(horizontal: false, vertical: true)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
            }
            Text(verbatim: card.footer)
                .font(Theme.label)
                .foregroundStyle(Theme.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(EdgeInsets(top: 12, leading: 16, bottom: 12, trailing: 14))
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.rail, in: RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Theme.hairline))
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Summary")
    }
}

/// One line in the card's place, as wide as the card: "Summarising 6 messages on this Mac…", or
/// why a summary can't be made. Text only, with no button (spec section 15).
struct SummaryStatusLine: View {
    let text: String

    var body: some View {
        Text(verbatim: text)
            .font(Theme.body)
            .foregroundStyle(Theme.secondary)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.vertical, 10)
            .padding(.horizontal, 16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.rail, in: RoundedRectangle(cornerRadius: 12))
            .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Theme.hairline))
    }
}
