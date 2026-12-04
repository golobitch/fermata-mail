import FermataCore
import FermataScreens
import SwiftUI

/// The foot of the main window (MainSending.dc.html, spec section 14), from the bottom up: the
/// banner while a send counts down, the line after an action, and the reopen or wake notice. Each
/// is the banner's capsule with the mock's shadow: the lowest 22 from the bottom, 8 apart, centred.
/// While the Outbox is open the banner hides: the Outbox shows the same controls.
struct SendBanner: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        let desk = model.sendDesk
        let now = desk.now()
        let outboxOpen = model.navigator.isOutboxOpen
        // It ticks only while a send counts down or a line waits to go. Fixture mode stays at the
        // fixture instant, so nothing there changes by the clock and a snapshot always reads 0:28.
        let ticks = model.syncController == nil ? [] : desk.ticks(after: now, outboxOpen: outboxOpen)
        if ticks.isEmpty {
            foot(at: now, outboxOpen: outboxOpen)
        } else {
            TimelineView(.explicit([now] + ticks)) { context in foot(at: context.date, outboxOpen: outboxOpen) }
                // A new schedule is a new timeline, so a second send or a new line always ticks.
                .id(ticks)
        }
    }

    private func foot(at now: Date, outboxOpen: Bool) -> some View {
        let foot = model.sendDesk.foot(at: now, outboxOpen: outboxOpen)
        let actions = SendActions(model: model)
        return VStack(spacing: 8) {
            if let notice = foot.notice {
                HStack(spacing: 10) {
                    Text(notice).font(.system(size: 13, weight: .semibold))
                    Button {
                        model.sendDesk.dismissNotice()
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(Theme.secondary)
                            .frame(width: 28, height: 28)
                            .contentShape(Circle())
                    }
                    .buttonStyle(.plain)
                    .help("Close")
                    .accessibilityLabel("Close")
                }
                .modifier(SendCapsule(trailing: 8))
                .modifier(Floating())
            }
            if let line = foot.line {
                Text(line)
                    .font(.system(size: 13, weight: .semibold))
                    .modifier(SendCapsule())
                    .modifier(Floating())
            }
            if let banner = foot.banner {
                SendBannerPill(clock: banner.clock, about: banner.about, moreWaiting: banner.moreWaiting,
                               openOutbox: { actions.openOutbox() },
                               undo: { actions.undo(banner.sendID) },
                               edit: { open(actions.edit(banner.sendID)) },
                               sendNow: { actions.sendNow(banner.sendID) })
                    .modifier(Floating())
            }
        }
        // Never wider than the window: a long subject or line truncates, and the buttons stay.
        .padding(.horizontal, 22)
        .padding(.bottom, 22)
    }

    private func open(_ draftID: Draft.ID?) {
        if let draftID { openWindow(id: WindowID.compose, value: draftID) }
    }
}

/// The mock's shadow under each capsule, cast by the capsule as a whole, not by its text. The
/// mock's is black at 14%; the palette's one shadow, `segmentShadow`, is black at 12% (spec section 13).
private struct Floating: ViewModifier {
    func body(content: Content) -> some View {
        content
            .compositingGroup()
            .shadow(color: Theme.segmentShadow, radius: 12, y: 8)
    }
}
