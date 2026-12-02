import FermataCore
import FermataScreens
import SwiftUI

/// "Sending… Undo" at the foot of the main window while a send waits out its undo window
/// (tasks 2.4 and 2.5b). Undo reopens the draft.
struct SendBanner: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        if let pending = model.pendingSend {
            HStack(spacing: 12) {
                Text("Sending…").font(Theme.body)
                Button("Undo") {
                    if let draftID = SendUndo.undo(model) { openWindow(id: WindowID.compose, value: draftID) }
                }
                .keyboardShortcut(for: "Undo Send")
            }
            .padding(.horizontal, 16)
            .frame(height: 36)
            .background(Theme.rail, in: Capsule())
            .overlay(Capsule().stroke(Theme.hairline))
            .padding(.bottom, 16)
            .task(id: pending.actionID) {
                try? await Task.sleep(for: .seconds(max(0, pending.until.timeIntervalSinceNow)))
                if model.pendingSend?.actionID == pending.actionID { model.pendingSend = nil }
            }
        }
    }
}
