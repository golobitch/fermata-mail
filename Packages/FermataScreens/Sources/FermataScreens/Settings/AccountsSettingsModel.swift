import FermataCore
import Foundation

/// Labels for the Accounts pane (Accounts.dc.html).
public enum AccountsSettingsModel {
    public static func meta(for account: Account) -> String {
        switch account.provider {
        case .google: "\(account.serviceName) · signed in with OAuth"
        case .iCloud: "\(account.serviceName) · app-specific password"
        case .standards: "\(account.serviceName) · IMAP, SMTP and CalDAV"
        }
    }

    public static func status(for account: Account, now: Date, _ calendar: Calendar) -> String {
        switch account.syncStatus {
        case .needsSignIn: return "Needs sign-in"
        case .failing: return "Sync failed"
        case .ok: break
        }
        guard let last = account.lastSyncedAt else { return account.syncsMail ? "Syncing…" : "Not synced yet" }
        return "Synced \(AppFormat.relative(last, now: now, calendar))"
    }

    /// Why a sync is failing, for the row's second line (task 2.0a).
    public static func detail(for account: Account) -> String? {
        guard case .failing(let reason) = account.syncStatus else { return nil }
        return reason
    }

    /// How far the first sync has got; `nil` once it has finished (task 1.9).
    public static func progress(for account: Account, messageCount: Int) -> String? {
        guard account.syncsMail, account.syncStatus == .ok, account.lastSyncedAt == nil else { return nil }
        let count = messageCount.formatted(.number.locale(Locale(identifier: "en_GB")))
        return "\(count) \(messageCount == 1 ? "message" : "messages") so far"
    }

    /// RF-3: the row offers "Sign in again" when the provider refused the stored password.
    public static func offersSignInAgain(_ account: Account) -> Bool {
        account.syncStatus == .needsSignIn
    }

    /// Colours for new accounts, in the order they are handed out: the mock's three, then three
    /// more that stay apart from them and from the accent.
    static let accountPalette = ["#3B6FE0", "#F09A1A", "#5B2A86", "#2E8B57", "#C2410C", "#B03A78"]

    /// The first colour no account has yet; past six accounts, the palette comes round again.
    static func newAccountColour(among accounts: [Account]) -> String {
        let used = Set(accounts.map { $0.colorHex.uppercased() })
        return accountPalette.first { !used.contains($0.uppercased()) } ?? accountPalette[accounts.count % accountPalette.count]
    }

    /// The built-in calendar, listed like an account.
    public static let localRow = (label: "On this Mac", meta: "Built-in calendar · no account, stored locally", status: "Local only")

    /// What can be added: only what the spec supports (spec section 6).
    public static let providers: [(mark: String, name: String, syncs: String, auth: String)] = [
        ("G", "Google", "Mail · Calendar", "Sign in with Google"),
        ("i", "iCloud", "Mail · Calendar", "App-specific password"),
        ("@", "Other mail", "Mail", "IMAP and SMTP settings"),
        ("31", "Calendar only", "Calendar", "CalDAV server"),
    ]
}
