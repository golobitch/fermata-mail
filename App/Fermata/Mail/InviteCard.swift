import FermataCore
import FermataScreens
import SwiftUI

/// The invite card (Main.dc.html, main section): details and RSVP on the left, the hours
/// around the invitation on the right; stacks when the pane is narrow.
struct InviteCard: View {
    @Environment(AppModel.self) private var model
    let card: InviteCardModel

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .top, spacing: 0) {
                // Ideal widths from the mock's flex bases, so wrapping text does not force the stacked layout.
                details.frame(minWidth: 280, idealWidth: 280, maxWidth: .infinity, alignment: .leading)
                Rectangle().fill(Theme.hairline).frame(width: 1)
                timeline.frame(minWidth: 220, idealWidth: 220, maxWidth: .infinity)
            }
            VStack(spacing: 0) {
                details.frame(maxWidth: .infinity, alignment: .leading)
                Rectangle().fill(Theme.hairline).frame(height: 1)
                timeline
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(Theme.hairline))
    }

    private var details: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Invitation").font(Theme.labelBold).foregroundStyle(Theme.secondary)
            VStack(alignment: .leading, spacing: 2) {
                Text(card.dateTitle).font(.system(size: 17, weight: .bold))
                Text(card.timeAndPlace).font(Theme.body)
                Text(card.summary).font(.system(size: 12)).foregroundStyle(Theme.secondary)
            }
            if let clash = card.clash {
                WarningNote(text: clash)
            }
            FlowLayout {
                AccentButton(title: "Accept") {}
                OutlineButton(title: "Maybe") {}
                OutlineButton(title: "Decline") {}
                if let propose = card.proposeLabel {
                    Button(propose) {}
                        .buttonStyle(.plain)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(Theme.accentText)
                        .padding(.horizontal, 8)
                        .frame(height: 28)
                }
            }
            .padding(.top, 2)
        }
        .padding(.vertical, 16)
        .padding(.horizontal, 18)
    }

    private var timeline: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(card.timelineTitle).font(Theme.labelBold).foregroundStyle(Theme.secondary)
            TimelineGrid(card: card, calendar: model.calendar)
                .frame(height: CGFloat(card.window.duration / 3600) * InviteCardModel.pointsPerHour - 4)
        }
        .padding(.vertical, 16)
        .padding(.horizontal, 18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.panel)
    }
}

/// Hour lines and blocks at 56 pt per hour, side by side where they overlap.
private struct TimelineGrid: View {
    let card: InviteCardModel
    let calendar: Calendar

    var body: some View {
        GeometryReader { proxy in
            let scale = InviteCardModel.pointsPerHour / 3600
            let hours = Int(card.window.duration / 3600)
            ZStack(alignment: .topLeading) {
                ForEach(0..<hours, id: \.self) { index in
                    let y = CGFloat(index) * InviteCardModel.pointsPerHour
                    let hour = calendar.component(.hour, from: card.window.start) + index
                    Text("\(hour)").font(Theme.label).foregroundStyle(Theme.secondary).offset(y: y - 2)
                    Rectangle().fill(Theme.hairline).frame(width: proxy.size.width - 24, height: 1).offset(x: 24, y: y + 6)
                }
                ForEach(Array(card.timeline.enumerated()), id: \.offset) { _, block in
                    let columnWidth = (proxy.size.width - 28) / CGFloat(block.slot.columnCount)
                    TimelineBlockView(block: block)
                        .frame(
                            width: columnWidth - (block.slot.columnCount > 1 ? 4 : 0),
                            height: max(18, CGFloat(block.end.timeIntervalSince(block.start)) * scale - 2))
                        .offset(
                            x: 28 + CGFloat(block.slot.column) * columnWidth,
                            y: 7 + CGFloat(block.start.timeIntervalSince(card.window.start)) * scale)
                }
            }
        }
    }
}

private struct TimelineBlockView: View {
    let block: TimelineBlock
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        switch block.kind {
        case .event(let title, let colorHex):
            let tint = Theme.eventTint(colorHex, in: Appearance(colorScheme))
            label(title, weight: .semibold, colour: tint.text)
                .background(tint.background, in: RoundedRectangle(cornerRadius: 6))
        case .invite:
            // Hollow, like the week grid's placeholder (DarkMain.dc.html).
            label("This invite", weight: .semibold, colour: Theme.text)
                .background(Theme.content, in: RoundedRectangle(cornerRadius: 6))
                .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(Theme.accentText, style: StrokeStyle(lineWidth: 1.5, dash: [4, 3])))
        case .free(let text):
            label(text, weight: .regular, colour: Theme.secondary)
                .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(Theme.dashed, style: StrokeStyle(lineWidth: 1, dash: [4, 3])))
        }
    }

    private func label(_ text: String, weight: Font.Weight, colour: Color) -> some View {
        Text(text)
            .font(.system(size: 11, weight: weight))
            .foregroundStyle(colour)
            .lineLimit(1)
            .padding(.vertical, 4)
            .padding(.horizontal, 8)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

/// The amber note used for clashes and warnings.
struct WarningNote: View {
    let text: String

    var body: some View {
        HStack(alignment: .top, spacing: 7) {
            Image(systemName: "exclamationmark.triangle").font(.system(size: 11, weight: .semibold)).padding(.top, 1)
            Text(text).font(.system(size: 12)).fixedSize(horizontal: false, vertical: true)
        }
        .foregroundStyle(Theme.warningText)
        .padding(.vertical, 8)
        .padding(.horizontal, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.warningBackground, in: RoundedRectangle(cornerRadius: 8))
    }
}

/// Accent-filled button, 28 pt high (Accept, Send).
struct AccentButton: View {
    let title: String
    var height: CGFloat = 28
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Theme.onAccent)
                .padding(.horizontal, 14)
                .frame(height: height)
                .background(Theme.accent, in: RoundedRectangle(cornerRadius: 7))
        }
        .buttonStyle(.plain)
        .fixedSize()
    }
}

/// White button with a grey border (Maybe, Decline, Edit first).
struct OutlineButton: View {
    let title: String
    var height: CGFloat = 28
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(Theme.body)
                .foregroundStyle(Theme.text)
                .padding(.horizontal, 12)
                .frame(height: height)
                .background(Theme.elevated, in: RoundedRectangle(cornerRadius: 7))
                .overlay(RoundedRectangle(cornerRadius: 7).stroke(Theme.control))
        }
        .buttonStyle(.plain)
        .fixedSize()
    }
}
