import FermataCore
import Foundation
import SwiftUI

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
        switch account.syncStatus {
        case .needsSignIn: return "Needs sign-in"
        case .failing: return "Sync failed"
        case .ok: break
        }
        guard let last = account.lastSyncedAt else { return account.syncsMail ? "Syncing…" : "Not synced yet" }
        return "Synced \(AppFormat.relative(last, now: now, calendar))"
    }

    /// Why a sync is failing, for the row's second line (task 2.0a).
    static func detail(for account: Account) -> String? {
        guard case .failing(let reason) = account.syncStatus else { return nil }
        return reason
    }

    /// How far the first sync has got; `nil` once it has finished (task 1.9).
    static func progress(for account: Account, messageCount: Int) -> String? {
        guard account.syncsMail, account.syncStatus == .ok, account.lastSyncedAt == nil else { return nil }
        let count = messageCount.formatted(.number.locale(Locale(identifier: "en_GB")))
        return "\(count) \(messageCount == 1 ? "message" : "messages") so far"
    }

    /// RF-3: the row offers "Sign in again" when the provider refused the stored password.
    static func offersSignInAgain(_ account: Account) -> Bool {
        account.syncStatus == .needsSignIn
    }

    /// An account row's switch, bound by ID: once the account is removed it reads off and
    /// ignores writes, where an index into the list would point past its end.
    static func switchBinding(_ model: AppModel, _ id: Account.ID, _ keyPath: WritableKeyPath<Account, Bool>) -> Binding<Bool> {
        Binding(
            get: { model.accounts.first { $0.id == id }?[keyPath: keyPath] ?? false },
            set: { value in
                guard let index = model.accounts.firstIndex(where: { $0.id == id }) else { return }
                model.accounts[index][keyPath: keyPath] = value
            })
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
