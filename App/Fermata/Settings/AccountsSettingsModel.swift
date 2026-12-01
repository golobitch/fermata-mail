import FermataCore
import Foundation

/// Labels for the Accounts pane (Accounts.dc.html).
enum AccountsSettingsModel {
    static func meta(for account: Account) -> String {
        switch account.provider {
        case .google: "\(account.serviceName) · signed in with OAuth"
        case .iCloud: "\(account.serviceName) · app-specific password"
        case .standards: "\(account.serviceName) · IMAP, SMTP and CalDAV"
        }
    }

    static func status(for account: Account, now: Date, _ calendar: Calendar) -> String {
        guard let last = account.lastSyncedAt else { return "Not synced yet" }
        return "Synced \(AppFormat.relative(last, now: now, calendar))"
    }

    /// The built-in calendar, listed like an account.
    static let localRow = (label: "On this Mac", meta: "Built-in calendar · no account, stored locally", status: "Local only")

    /// What can be added: only what the spec supports (spec section 6).
    static let providers: [(mark: String, name: String, syncs: String, auth: String)] = [
        ("G", "Google", "Mail · Calendar", "Sign in with Google"),
        ("i", "iCloud", "Mail · Calendar", "App-specific password"),
        ("@", "Other mail", "Mail", "IMAP and SMTP settings"),
        ("31", "Calendar only", "Calendar", "CalDAV server"),
    ]
}
