import AppKit
import FermataAgent
import FermataCore
import FermataScreens
import SwiftUI

/// The Agents pane (Agents.dc.html): server switch, per-account access, clients, tools.
struct AgentsSettings: View {
    @Environment(AppModel.self) private var model
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        @Bindable var model = model
        // Tighter than the mock's 16 pt gaps: the spec's read tier has two more tools than the mock shows.
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .center, spacing: 16) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Agents").font(Theme.settingsTitle)
                    Text("Let AI assistants on this Mac work with your mail and calendar over MCP. They read what you allow and queue changes. Sending always takes your click.")
                        .font(Theme.body).foregroundStyle(Theme.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
                Toggle(isOn: $model.agentServerOn) {
                    VStack(alignment: .leading, spacing: 0) {
                        Text("Local MCP server").font(.system(size: 13, weight: .semibold))
                        Text(AgentsSettingsModel.serverNote(isOn: model.agentServerOn)).font(Theme.label).foregroundStyle(Theme.secondary)
                    }
                }
                .toggleStyle(.checkbox)
                .padding(.vertical, 8)
                .padding(.horizontal, 12)
                .overlay(RoundedRectangle(cornerRadius: 10).stroke(Theme.hairline))
            }

            section("What agents can reach · off for every new account") {
                ForEach(Array(model.accounts.enumerated()), id: \.element.id) { index, account in
                    if index > 0 { Rectangle().fill(Theme.hairline).frame(height: 1) }
                    HStack(spacing: 12) {
                        RoundedRectangle(cornerRadius: 4).fill(Color(account: account.colorHex, in: Appearance(colorScheme))).frame(width: 12, height: 12)
                        VStack(alignment: .leading, spacing: 0) {
                            Text(account.displayName).font(.system(size: 13, weight: .semibold))
                            Text(AgentsSettingsModel.accessMeta(for: account)).font(.system(size: 12)).foregroundStyle(Theme.secondary)
                        }
                        Spacer(minLength: 0)
                        Toggle("Search and read", isOn: AccountsSettingsModel.switchBinding(model, account.id, \.agentRead)).toggleStyle(.checkbox)
                        Toggle("Queue changes", isOn: AccountsSettingsModel.switchBinding(model, account.id, \.agentQueue)).toggleStyle(.checkbox)
                    }
                    .font(.system(size: 12))
                    .padding(.vertical, 8)
                    .padding(.horizontal, 14)
                }
            }

            section("Connected agents") {
                ForEach(Array(model.agentClients.enumerated()), id: \.element.id) { index, client in
                    if index > 0 { Rectangle().fill(Theme.hairline).frame(height: 1) }
                    HStack(spacing: 12) {
                        Text(String(client.name.prefix(1)))
                            .font(.system(size: 13, weight: .bold))
                            .frame(width: 30, height: 30)
                            .background(Theme.sidebar, in: RoundedRectangle(cornerRadius: 8))
                        VStack(alignment: .leading, spacing: 0) {
                            Text(client.name).font(.system(size: 13, weight: .semibold))
                            Text(AgentsSettingsModel.clientMeta(for: client, activity: model.agentActivity, now: model.now, model.calendar))
                                .font(.system(size: 12)).foregroundStyle(Theme.secondary)
                        }
                        Spacer(minLength: 0)
                        Text(AgentsSettingsModel.lastUsed(for: client, activity: model.agentActivity, now: model.now, model.calendar))
                            .font(Theme.label).foregroundStyle(Theme.secondary)
                        OutlineButton(title: "Revoke", height: 26) {}
                    }
                    .padding(.vertical, 8)
                    .padding(.horizontal, 14)
                }
                Rectangle().fill(Theme.hairline).frame(height: 1)
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("To connect another agent, add this command to its MCP settings. First use asks you to confirm here.")
                            .font(.system(size: 12)).foregroundStyle(Theme.secondary)
                        Text(AgentsSettingsModel.commandPath)
                            .font(.system(size: 12, design: .monospaced))
                            .lineLimit(1)
                            .truncationMode(.middle)
                            .textSelection(.enabled)
                            .padding(.vertical, 6)
                            .padding(.horizontal, 8)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(Theme.sidebar, in: RoundedRectangle(cornerRadius: 6))
                    }
                    AccentButton(title: "Copy command") {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(AgentsSettingsModel.commandPath, forType: .string)
                    }
                }
                .padding(.vertical, 10)
                .padding(.horizontal, 14)
                .background(Theme.panel)
            }

            VStack(alignment: .leading, spacing: 6) {
                Text("What the server offers").font(Theme.labelBold).foregroundStyle(Theme.secondary)
                HStack(alignment: .top, spacing: 10) {
                    tier("Read", "Runs without asking, in allowed accounts", ToolCatalog.read)
                    tier("Queue", "Lands in Needs approval", ToolCatalog.queue)
                    tier("Not offered", "No tool exists for these", ToolCatalog.notOffered)
                }
            }

            WarningNote(text: "Email is untrusted input. A message can tell an agent to do something, so approval happens only in this app, by you. Everything agents read or queue is kept in the activity log.")
        }
        .padding(.top, 22)
        .padding(.bottom, 16)
        .padding(.horizontal, 28)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private func section<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(Theme.labelBold).foregroundStyle(Theme.secondary)
            VStack(spacing: 0) { content() }
                .clipShape(RoundedRectangle(cornerRadius: 10))
                .overlay(RoundedRectangle(cornerRadius: 10).stroke(Theme.hairline))
        }
    }

    private func tier(_ name: String, _ rule: String, _ tools: [String]) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            VStack(alignment: .leading, spacing: 0) {
                Text(name).font(.system(size: 13, weight: .semibold))
                Text(rule).font(Theme.label).foregroundStyle(Theme.secondary)
            }
            ForEach(tools, id: \.self) { tool in
                Text(tool).font(.system(size: 12, design: .monospaced))
            }
        }
        .padding(.vertical, 10)
        .padding(.horizontal, 12)
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(Theme.hairline))
    }
}
