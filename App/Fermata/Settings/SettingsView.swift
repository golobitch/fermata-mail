import FermataScreens
import SwiftUI

/// The Settings scene: a sidebar with Appearance, Compose, Summaries, Accounts, Agents and
/// Shortcuts (Appearance.dc.html, Accounts.dc.html, Agents.dc.html; Summaries, spec section 15).
struct SettingsView: View {
    @Environment(AppModel.self) private var model
    /// The window's title band, which the Settings scene adds above any content size.
    @State private var titleBand: CGFloat = 0

    var body: some View {
        let pane = model.navigator.settingsPane
        HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 0) {
                Color.clear.frame(height: Theme.headerHeight)
                Text("Settings")
                    .font(Theme.labelBold).foregroundStyle(Theme.secondary)
                    .padding(.horizontal, 8).padding(.bottom, 8)
                row("Appearance", .appearance, isSelected: pane == .appearance)
                row("Compose", .compose, isSelected: pane == .compose)
                row("Summaries", .summaries, isSelected: pane == .summaries)
                row("Accounts", .accounts, isSelected: pane == .accounts)
                row("Agents", .agents, isSelected: pane == .agents)
                row("Shortcuts", .shortcuts, isSelected: pane == .shortcuts)
                Spacer()
                LinkButton(link: pane == .agents ? .backToApprovals : .backToMail) {
                    Label(pane == .agents ? "Back to approvals" : "Back to mail", systemImage: "chevron.left")
                        .font(Theme.body)
                        .padding(.horizontal, 8)
                        .frame(maxWidth: .infinity, minHeight: 28, alignment: .leading)
                }
            }
            .padding(.horizontal, 10)
            .padding(.bottom, 12)
            .frame(width: Theme.settingsSidebarWidth)
            .frame(maxHeight: .infinity)
            .background(Theme.sidebar)
            Rectangle().fill(Theme.sidebarBorder).frame(width: 1)
            Group {
                switch pane {
                case .appearance: AppearanceSettings()
                case .compose: ComposeSettings()
                case .summaries: SummariesSettings()
                case .accounts: AccountsSettings()
                case .agents: AgentsSettings()
                case .shortcuts: ShortcutsSettings()
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .foregroundStyle(Theme.text)
        .background(Theme.content)
        // Full height, extending up under the title band; the window sizes from the shorter frame.
        .frame(width: 1000, height: pane == .agents ? 800 : 740)
        .frame(width: 1000, height: (pane == .agents ? 800 : 740) - titleBand, alignment: .bottom)
        .background(WindowAccessor { window in
            titleBand = window.frame.height - window.contentLayoutRect.height
        })
    }

    private func row(_ title: String, _ target: SettingsPane, isSelected: Bool) -> some View {
        LinkButton(link: .settingsPane(target)) {
            Text(title)
                .font(.system(size: 13, weight: isSelected ? .semibold : .regular))
                .padding(.horizontal, 8)
                .frame(maxWidth: .infinity, minHeight: 28, alignment: .leading)
                .background(isSelected ? Theme.selectedRow : .clear, in: RoundedRectangle(cornerRadius: 6))
        }
    }
}
