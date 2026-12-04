import AppKit
import FermataScreens
import SwiftUI

/// The main window: sidebar, divider, current screen.
struct MainWindow: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openWindow) private var openWindow
    @Environment(\.openSettings) private var openSettings
    @Environment(\.dismissWindow) private var dismissWindow
    @State private var appliedLaunch = false

    var body: some View {
        HStack(spacing: 0) {
            sidebar
                .frame(width: Theme.sidebarWidth)
                .frame(maxHeight: .infinity, alignment: .top)
                .background(Theme.sidebar)
            Rectangle().fill(Theme.sidebarBorder).frame(width: 1)
            screen
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .background(Theme.content)
        .foregroundStyle(Theme.text)
        .overlay(alignment: .bottom) { SendBanner() }
        .focusedSceneValue(\.mailWindowFocused, true)
        .frame(minWidth: 1100, minHeight: 700)
        .ignoresSafeArea()
        .background(WindowAccessor { window in applyLaunchScreen(window) })
    }

    @ViewBuilder private var sidebar: some View {
        switch model.navigator.screen {
        case .calendar: CalendarSidebar()
        default: MailSidebar()
        }
    }

    @ViewBuilder private var screen: some View {
        switch model.navigator.screen {
        case .mail(.outbox): OutboxScreen()
        case .mail: MailScreen()
        case .calendar: CalendarScreen()
        case .subscriptions: SubscriptionsScreen()
        case .approvals: ApprovalsScreen()
        }
    }

    /// `-screen <name>`: open that screen, and size the window exactly like the mock's frame.
    private func applyLaunchScreen(_ window: NSWindow) {
        guard !appliedLaunch, let name = LaunchOptions().screen else { return }
        appliedLaunch = true
        window.setContentSize(NSSize(width: 1440, height: 940))
        window.center()
        WindowEffectPerformer(openWindow: openWindow, openSettings: openSettings, dismissWindow: dismissWindow)
            .perform(model.applyLaunch(screen: name))
        #if DEBUG
        // `-calendarMode day|month` (Debug only): Calendar's other two views for `scripts/snapshots.sh`.
        if let title = UserDefaults.standard.string(forKey: "calendarMode"),
            let mode = CalendarViewMode.allCases.first(where: { $0.title.lowercased() == title }) {
            model.calendarNavigation.switchMode(mode, model.calendar)
        }
        // `-message <id>` (Debug only): that message in the reading pane, for the bodies in
        // `scripts/snapshots.sh` (DM5). One outside the list shows with no row selected.
        if let id = UserDefaults.standard.string(forKey: "message").flatMap(UUID.init(uuidString:)),
            model.messages.contains(where: { $0.id == id }) {
            model.navigator.selectedMessageID = id
        }
        // `-showOriginal YES` (Debug only): the selected message in its original colours, with the
        // bar above it, as "Show original" shows it, for the snapshot set (DM6). In light nothing
        // changes, as with the button.
        if UserDefaults.standard.bool(forKey: "showOriginal"), let id = model.navigator.selectedMessageID {
            model.originalColoursForEmail[id] = true
        }
        #endif
    }
}

/// Hands the hosting NSWindow to a closure once the view is in a window.
struct WindowAccessor: NSViewRepresentable {
    let onWindow: (NSWindow) -> Void

    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        DispatchQueue.main.async { [weak view] in
            if let window = view?.window { onWindow(window) }
        }
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {}
}

/// A pane title row, 52 pt high, as every pane in the mock has.
struct PaneHeader<Content: View>: View {
    @ViewBuilder let content: () -> Content

    var body: some View {
        HStack(spacing: 8) { content() }
            .frame(height: Theme.headerHeight)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}
