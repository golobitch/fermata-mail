import FermataAgent
import FermataCore
import FermataScreens
import Foundation

/// Labels for the Agents pane (Agents.dc.html).
enum AgentsSettingsModel {
    static func serverNote(isOn: Bool) -> String {
        isOn ? "On · this Mac only · while Fermata is open" : "Off · no agent can connect"
    }

    static func accessMeta(for account: Account) -> String {
        account.agentRead || account.agentQueue
            ? "\(account.serviceName) · mail and calendar"
            : "\(account.serviceName) · hidden from agents"
    }

    /// "Chat app on this Mac · 4 reads, 2 queued today", or the last seven days as "this week".
    static func clientMeta(for client: AgentClient, activity: [AgentActivity], now: Date, _ calendar: Calendar) -> String {
        let own = activity.filter { $0.clientID == client.id }
        let today = own.filter { calendar.isDate($0.at, inSameDayAs: now) }
        let weekStart = calendar.date(byAdding: .day, value: -7, to: now) ?? now
        let (calls, period) = today.isEmpty ? (own.filter { $0.at >= weekStart }, "this week") : (today, "today")
        let reads = calls.filter { ToolCatalog.read.contains($0.tool) }.count
        let queued = calls.filter { ToolCatalog.queue.contains($0.tool) }.count
        return "\(client.detail) · \(reads) \(reads == 1 ? "read" : "reads"), \(queued) queued \(period)"
    }

    /// "Used 3 min ago", "Used yesterday", "Used at 08:12", "Used on Thu 26 Nov".
    static func lastUsed(for client: AgentClient, activity: [AgentActivity], now: Date, _ calendar: Calendar) -> String {
        guard let last = activity.filter({ $0.clientID == client.id }).map(\.at).max() ?? client.lastUsedAt else {
            return "Not used yet"
        }
        let label = AppFormat.relative(last, now: now, calendar)
        switch label {
        case "Yesterday": return "Used yesterday"
        case "just now": return "Used just now"
        case _ where label.hasSuffix("ago"): return "Used \(label)"
        case _ where label.contains(":"): return "Used at \(label)"
        default: return "Used on \(label)"
        }
    }

    /// The shim inside this app's bundle, to paste into an agent's MCP settings.
    static var commandPath: String {
        Bundle.main.bundleURL.appending(path: "Contents/MacOS/fermata-mcp").path
    }
}
