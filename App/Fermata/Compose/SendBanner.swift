import FermataCore
import FermataScreens
import SwiftUI

/// The foot of the main window (MainSending.dc.html, spec section 14): the reopen or wake notice
/// above the banner while a send counts down, or above the line after an action. Each is the
/// banner's capsule with the mock's shadow: 22 from the bottom, 8 apart, centred.
struct SendBanner: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        let desk = model.sendDesk
        let now = desk.now()
        // It ticks only while a send counts down or a line waits to go. Fixture mode stays at the
        // fixture instant, so nothing there changes by the clock and a snapshot always reads 0:28.
        let ticks = model.syncController == nil ? [] : desk.ticks(after: now, outboxOpen: false)
        if ticks.isEmpty {
            foot(at: now)
        } else {
            TimelineView(.explicit([now] + ticks)) { context in foot(at: context.date) }
        }
    }

    private func foot(at now: Date) -> some View {
        let desk = model.sendDesk
        let actions = SendActions(model: model)
        return VStack(spacing: 8) {
            if let notice = desk.notice {
                HStack(spacing: 10) {
                    Text(notice).font(.system(size: 13, weight: .semibold))
                    Button {
                        desk.dismissNotice()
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
            if let banner = desk.banner(at: now, outboxOpen: false) {
                SendBannerPill(clock: banner.clock, about: banner.about, moreWaiting: banner.moreWaiting,
                               undo: { open(actions.undoSend()) },
                               edit: { open(actions.edit(banner.sendID)) },
                               sendNow: { actions.sendNow(banner.sendID) })
                    .modifier(Floating())
            } else if let line = desk.line(at: now) {
                Text(line)
                    .font(.system(size: 13, weight: .semibold))
                    .modifier(SendCapsule())
                    .modifier(Floating())
            }
        }
        .padding(.bottom, 22)
    }

    private func open(_ draftID: Draft.ID?) {
        if let draftID { openWindow(id: WindowID.compose, value: draftID) }
    }
}

/// The mock's shadow under each capsule, cast by the capsule as a whole, not by its text.
private struct Floating: ViewModifier {
    func body(content: Content) -> some View {
        content
            .compositingGroup()
            .shadow(color: Theme.bannerShadow, radius: 12, y: 8)
    }
}

/// Undo, Edit and Send now on the banner, and Open Draft on the failure notice, all through the
/// send desk (spec section 14). Undo and Edit answer with the draft whose Compose window to open:
/// only an Edit that won, or one on a failed send, opens one.
struct SendActions {
    let model: AppModel

    /// Undo Send, the banner's Undo and ⌘Z (plan call 9): Undo on the banner's send. The draft
    /// goes back to Drafts, and no window opens.
    func undoSend() -> Draft.ID? {
        let desk = model.sendDesk
        guard let id = desk.undoSendTarget(outboxOpen: false, selectedInOutbox: nil, at: desk.now()) else { return nil }
        return Self.draftToOpen(desk.undo(id))
    }

    /// Edit, and Open Draft (owner's answer 4): the send is taken back first, unless it failed.
    func edit(_ id: OutboxAction.ID) -> Draft.ID? {
        Self.draftToOpen(model.sendDesk.edit(id))
    }

    func sendNow(_ id: OutboxAction.ID) {
        let desk = model.sendDesk
        desk.sendNow(id, at: desk.now())
    }

    private static func draftToOpen(_ outcome: SendOutcome) -> Draft.ID? {
        if case .editing(let draftID) = outcome { draftID } else { nil }
    }
}
