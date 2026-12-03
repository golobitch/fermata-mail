import FermataScreens
import SwiftUI

/// "Sending… Undo" at the foot of the main window while a send counts down (tasks 2.4 and
/// 2.5b). It shows the send desk's banner send; Undo goes through the desk, puts the draft back
/// in Drafts and opens no window. Send delay task 8 gives it the mock's look.
struct SendBanner: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        if !model.sendDesk.sends.isEmpty {
            TimelineView(.periodic(from: .now, by: 1)) { context in
                // Fixture mode counts from the fixture instant, so a snapshot always reads the same.
                let now = model.syncController == nil ? model.now : context.date
                if let banner = model.sendDesk.banner(at: now, outboxOpen: false) {
                    HStack(spacing: 12) {
                        Text("Sending…").font(Theme.body)
                        Button("Undo") { model.sendDesk.undo(banner.sendID) }
                            .keyboardShortcut(for: "Undo Send")
                    }
                    .padding(.horizontal, 16)
                    .frame(height: 36)
                    .background(Theme.rail, in: Capsule())
                    .overlay(Capsule().stroke(Theme.hairline))
                    .padding(.bottom, 16)
                }
            }
        }
    }
}
