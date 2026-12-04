import FermataCore
import FermataScreens
import SwiftUI

/// The Outbox (Outbox.dc.html, spec section 14): every waiting send | the selected send | the
/// Today rail. It looks the same in either Mail layout: it holds a few sends, and their actions
/// are in the pane. While it is open the banner hides, and the pane's Undo takes Undo Send (⌘Z).
struct OutboxScreen: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let outbox = OutboxModel(model: model)
        let selected = outbox.row(model.navigator.selectedSendID)
        HStack(spacing: 0) {
            OutboxList(outbox: outbox, selectedID: selected?.id)
                .listColumn()
            Rectangle().fill(Theme.hairline).frame(width: 1)
            Group {
                if let selected {
                    OutboxPaneView(pane: OutboxPane(row: selected, model: model)).id(selected.id)
                } else if !outbox.rows.isEmpty {
                    Text("No message selected").font(Theme.body).foregroundStyle(Theme.secondary)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    Color.clear
                }
            }
            .detailColumn()
            Rectangle().fill(Theme.hairline).frame(width: 1)
            TodayRail(rail: TodayRailModel(model: model))
        }
    }
}

/// The list column (Outbox.dc.html, section): the title and its line, the rows, and the footer.
private struct OutboxList: View {
    @Environment(AppModel.self) private var model
    let outbox: OutboxModel
    let selectedID: OutboxAction.ID?

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            PaneHeader {
                VStack(alignment: .leading, spacing: 0) {
                    Text("Outbox").font(Theme.paneTitle)
                    Text(outbox.line).font(Theme.label).foregroundStyle(Theme.secondary).lineLimit(1)
                }
            }
            .padding(.leading, 18)
            .padding(.trailing, 14)

            ScrollView {
                SendClock { now in
                    VStack(spacing: 2) {
                        ForEach(outbox.rows) { row in
                            OutboxRowView(row: row, now: now, isSelected: row.id == selectedID) {
                                model.navigator.selectedSendID = row.id
                            }
                        }
                    }
                }
                .padding(.horizontal, 8)
            }

            Text(OutboxModel.footer)
                .font(Theme.label)
                .foregroundStyle(Theme.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 18)
                .padding(.top, 8)
                .padding(.bottom, 12)
        }
    }
}

/// One send: recipient and account, subject, first line, and the stage chip. Filled `accent`
/// while selected.
private struct OutboxRowView: View {
    @Environment(\.colorScheme) private var colorScheme
    let row: OutboxRow
    let now: Date
    let isSelected: Bool
    let select: () -> Void

    var body: some View {
        let secondary: Color = isSelected ? Theme.onAccent : Theme.secondary
        Button(action: select) {
            VStack(alignment: .leading, spacing: 1) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(row.to).font(.system(size: 13, weight: .bold)).lineLimit(1)
                    Spacer(minLength: 0)
                    HStack(spacing: 4) {
                        RoundedRectangle(cornerRadius: 2).fill(Color(account: row.accountColorHex, in: Appearance(colorScheme))).frame(width: 7, height: 7)
                        Text(row.accountName)
                    }
                    .font(Theme.label)
                    .foregroundStyle(secondary)
                    .fixedSize()
                }
                Text(row.subject).font(Theme.body).lineLimit(1)
                Text(row.firstLine).font(Theme.body).foregroundStyle(secondary).lineLimit(1)
                StageChip(text: row.status(at: now), tone: row.tone(at: now), isSelected: isSelected)
                    .padding(.top, 5)
            }
            .foregroundStyle(isSelected ? Theme.onAccent : Theme.text)
            .padding(.top, 8)
            .padding(.bottom, 9)
            .padding(.leading, 12)
            .padding(.trailing, 10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(isSelected ? Theme.accent : .clear, in: RoundedRectangle(cornerRadius: 8))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

/// "Sends in 0:28", "Couldn't send yet. Trying again" and the rest: 20 high, a clock before the
/// text. `chipOnSelection` on a selected row, `warningBackground` while tried again, `badBackground` once failed.
private struct StageChip: View {
    let text: String
    let tone: OutboxRow.Tone
    let isSelected: Bool

    var body: some View {
        let colours: (background: Color, text: Color) = switch (isSelected, tone) {
        case (true, _): (Theme.chipOnSelection, Theme.text)
        case (false, .plain): (Theme.field, Theme.text)
        case (false, .warning): (Theme.warningBackground, Theme.warningText)
        case (false, .failed): (Theme.badBackground, Theme.badText)
        }
        HStack(spacing: 5) {
            Image(systemName: tone == .failed ? "exclamationmark.circle" : "clock")
                .font(.system(size: 10, weight: .semibold))
            Text(text).lineLimit(1)
        }
        .font(.system(size: 11, weight: .semibold).monospacedDigit())
        .foregroundStyle(colours.text)
        .padding(.horizontal, 8)
        .frame(height: 20)
        .background(colours.background, in: RoundedRectangle(cornerRadius: 5))
    }
}

/// The selected send (Outbox.dc.html, main): its stage and actions, then the message as it will
/// go, its body in the locked-down body view.
private struct OutboxPaneView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openWindow) private var openWindow
    let pane: OutboxPane

    var body: some View {
        VStack(spacing: 0) {
            SendClock { now in header(at: now) }
            Rectangle().fill(Theme.hairline).frame(height: 1)
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    VStack(alignment: .leading, spacing: 12) {
                        Text(pane.row.subject).font(Theme.messageTitle).kerning(-0.2)
                        HStack(spacing: 10) {
                            Text("Me")
                                .font(.system(size: 12, weight: .semibold))
                                .frame(width: 36, height: 36)
                                .background(Theme.avatar, in: Circle())
                            VStack(alignment: .leading, spacing: 0) {
                                Text(pane.row.to).font(.system(size: 13, weight: .semibold))
                                Text(pane.fromLine).font(.system(size: 12)).foregroundStyle(Theme.secondary)
                            }
                        }
                    }
                    messageBody
                        .frame(maxWidth: 620, alignment: .leading)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.top, 24)
                .padding(.horizontal, 32)
                .padding(.bottom, 20)
            }
        }
    }

    /// "Sends in 0:28 from Work", then what this stage offers. The buttons act on this send by
    /// its ID; Undo carries Undo Send (⌘Z), which the hidden banner has given up.
    private func header(at now: Date) -> some View {
        HStack(spacing: 6) {
            // The buttons stay. In a narrow pane, or after a long failure reason, "from Work" goes
            // first, then "Sends in" leaves the clock alone. A word is never cut: when even that
            // doesn't fit, the row in the list still says it.
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 4) {
                    Text(pane.row.status(at: now)).fontWeight(.semibold)
                    Text(pane.from).foregroundStyle(Theme.secondary)
                }
                Text(pane.row.status(at: now)).fontWeight(.semibold)
                Text(pane.row.shortStatus(at: now)).fontWeight(.semibold)
                Color.clear.frame(width: 0, height: 0)
            }
            .lineLimit(1)
            .monospacedDigit()
            .frame(maxWidth: .infinity, alignment: .leading)
            ForEach(pane.row.actions(at: now), id: \.self) { action in
                button(action)
            }
        }
        .font(Theme.body)
        .padding(.leading, 32)
        .padding(.trailing, 16)
        .frame(height: Theme.headerHeight)
    }

    @ViewBuilder private func button(_ action: OutboxRow.Action) -> some View {
        let button = Button(action.title) { perform(action) }
        switch action {
        case .sendNow: button.buttonStyle(FilledPillButton())
        case .undo: button.buttonStyle(QuietPillButton()).keyboardShortcut(for: "Undo Send")
        case .edit, .openDraft, .dismiss: button.buttonStyle(QuietPillButton())
        }
    }

    private func perform(_ action: OutboxRow.Action) {
        if let draftID = SendActions(model: model).perform(action, on: pane.row.id) {
            openWindow(id: WindowID.compose, value: draftID)
        }
    }

    @ViewBuilder private var messageBody: some View {
        switch pane.body {
        case .html(let html):
            MessageBodyView(html: html, remote: .blocked) { url in NSWorkspace.shared.open(url) }
        case .paragraphs(let paragraphs):
            VStack(alignment: .leading, spacing: 10) {
                ForEach(Array(paragraphs.enumerated()), id: \.offset) { _, paragraph in
                    Text(paragraph)
                        .font(.system(size: 14))
                        .lineSpacing(7)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        case .loading:
            EmptyView()
        }
    }
}

/// Draws its content at the send desk's clock: the fixture instant in fixture mode, so a
/// snapshot reads 0:28, and in store mode again on each second a send counts down, as the banner
/// does. Nothing ticks once every clock has reached 0:00.
private struct SendClock<Content: View>: View {
    @Environment(AppModel.self) private var model
    @ViewBuilder let content: (Date) -> Content

    var body: some View {
        let desk = model.sendDesk
        let now = desk.now()
        let ticks = model.syncController == nil ? [] : desk.clockTicks(after: now)
        if ticks.isEmpty {
            content(now)
        } else {
            TimelineView(.explicit([now] + ticks)) { context in content(context.date) }
                // The counting sends' 0:00s fix every tick, so the timeline is new only when they
                // change, not each time the screen redraws.
                .id(desk.sends.compactMap { send -> Date? in
                    if case .counting(let until) = send.stage { return until }
                    return nil
                })
        }
    }
}
