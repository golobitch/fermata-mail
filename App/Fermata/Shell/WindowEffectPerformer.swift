import AppKit
import FermataScreens
import SwiftUI

/// Turns a link's `WindowEffect` into window actions. Built from a view's environment.
struct WindowEffectPerformer {
    let openWindow: OpenWindowAction
    let openSettings: OpenSettingsAction
    let dismissWindow: DismissWindowAction
    /// In store mode New Message starts a real draft (task 2.5b).
    var model: AppModel? = nil

    func perform(_ effect: WindowEffect?) {
        switch effect {
        case .openCompose:
            if let model, let draftID = MailActions(model: model).startNewMessage() {
                openWindow(id: WindowID.compose, value: draftID)
            } else {
                openWindow(id: WindowID.compose)
            }
        case .openSettings:
            openSettings()
        case .closeSettingsAndShowMain:
            // The link was clicked in the Settings window, so it is the key window.
            NSApp.keyWindow?.performClose(nil)
            openWindow(id: WindowID.main)
        case .closeCompose:
            dismissWindow()
        case nil:
            break
        }
    }
}

enum WindowID {
    static let main = "main"
    static let compose = "compose"
    static let about = "about"
}

/// A plain button that follows a prototype link.
struct LinkButton<Label: View>: View {
    let link: ShellLink
    @ViewBuilder let label: () -> Label

    @Environment(AppModel.self) private var model
    @Environment(\.openWindow) private var openWindow
    @Environment(\.openSettings) private var openSettings
    @Environment(\.dismissWindow) private var dismissWindow

    var body: some View {
        Button {
            WindowEffectPerformer(openWindow: openWindow, openSettings: openSettings, dismissWindow: dismissWindow, model: model)
                .perform(model.navigator.follow(link))
        } label: {
            label().contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}
