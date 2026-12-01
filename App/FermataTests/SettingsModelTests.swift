import FermataCore
import Testing
import SwiftUI
@testable import Fermata

struct AccountsSettingsModelTests {
    @Test func accountRows() throws {
        let model = try fixtureModel()
        let work = try #require(model.account(FixtureIDs.work))
        let personal = try #require(model.account(FixtureIDs.personal))
        let side = try #require(model.account(FixtureIDs.sideProject))
        #expect(AccountsSettingsModel.meta(for: work) == "Google Workspace · signed in with OAuth")
        #expect(AccountsSettingsModel.meta(for: personal) == "iCloud · app-specific password")
        #expect(AccountsSettingsModel.meta(for: side) == "Fastmail · IMAP, SMTP and CalDAV")
        #expect(AccountsSettingsModel.status(for: work, now: model.now, model.calendar) == "Synced just now")
        #expect(AccountsSettingsModel.status(for: side, now: model.now, model.calendar) == "Synced 2 min ago")
        #expect(AccountsSettingsModel.localRow.label == "On this Mac")
        #expect(AccountsSettingsModel.localRow.meta == "Built-in calendar · no account, stored locally")
        #expect(AccountsSettingsModel.localRow.status == "Local only")
    }
}

/// Task 1.9: rows of accounts in the store.
struct StoreAccountRowTests {
    /// Task 2.0a: the row says why a sync is failing.
    @Test func failingAccountShowsItsReason() {
        var account = iCloudAccount()
        account.syncStatus = .failing(reason: "The server refused to list mailboxes.")
        #expect(AccountsSettingsModel.detail(for: account) == "The server refused to list mailboxes.")
        account.syncStatus = .ok
        #expect(AccountsSettingsModel.detail(for: account) == nil)
        account.syncStatus = .needsSignIn
        #expect(AccountsSettingsModel.detail(for: account) == nil)
    }

    @Test func firstSyncShowsProgress() throws {
        let model = try fixtureModel()
        var account = iCloudAccount()
        #expect(AccountsSettingsModel.status(for: account, now: model.now, model.calendar) == "Syncing…")
        #expect(AccountsSettingsModel.progress(for: account, messageCount: 1_204) == "1,204 messages so far")
        #expect(AccountsSettingsModel.progress(for: account, messageCount: 1) == "1 message so far")

        account.lastSyncedAt = model.now
        #expect(AccountsSettingsModel.status(for: account, now: model.now, model.calendar) == "Synced just now")
        #expect(AccountsSettingsModel.progress(for: account, messageCount: 1_204) == nil)

        account.lastSyncedAt = nil
        account.syncsMail = false
        #expect(AccountsSettingsModel.status(for: account, now: model.now, model.calendar) == "Not synced yet")
        #expect(AccountsSettingsModel.progress(for: account, messageCount: 0) == nil)
    }

    @Test func failingAccountSaysSo() throws {
        let model = try fixtureModel()
        var account = iCloudAccount()
        account.lastSyncedAt = model.now
        account.syncStatus = .failing(reason: "Archive: no such mailbox")
        #expect(AccountsSettingsModel.status(for: account, now: model.now, model.calendar) == "Sync failed")
    }
}

/// Removing an account must not leave a switch bound to a stale row (final review).
struct AccountSwitchTests {
    @Test func switchOfARemovedAccountIsHarmless() throws {
        let model = try fixtureModel()
        let work = try #require(model.accounts.first)
        let mail = AccountsSettingsModel.switchBinding(model, work.id, \.syncsMail)
        #expect(mail.wrappedValue == work.syncsMail)
        mail.wrappedValue = false
        #expect(model.accounts.first?.syncsMail == false)

        model.accounts.removeAll { $0.id == work.id }

        #expect(mail.wrappedValue == false)
        mail.wrappedValue = true
        #expect(!model.accounts.contains { $0.id == work.id }, "writing to a removed account doesn't bring it back")
    }
}

struct AgentsSettingsModelTests {
    @Test func serverNote() {
        #expect(AgentsSettingsModel.serverNote(isOn: true) == "On · this Mac only · while Fermata is open")
        #expect(AgentsSettingsModel.serverNote(isOn: false) == "Off · no agent can connect")
    }

    @Test func accessRows() throws {
        let model = try fixtureModel()
        #expect(AgentsSettingsModel.accessMeta(for: try #require(model.account(FixtureIDs.work))) == "Google Workspace · mail and calendar")
        #expect(AgentsSettingsModel.accessMeta(for: try #require(model.account(FixtureIDs.sideProject))) == "Fastmail · hidden from agents")
    }

    @Test func clientRows() throws {
        let model = try fixtureModel()
        let desktop = try #require(model.agentClients.first { $0.name == "Desktop assistant" })
        let terminal = try #require(model.agentClients.first { $0.name == "Terminal agent" })
        #expect(AgentsSettingsModel.clientMeta(for: desktop, activity: model.agentActivity, now: model.now, model.calendar)
            == "Chat app on this Mac · 4 reads, 2 queued today")
        #expect(AgentsSettingsModel.lastUsed(for: desktop, activity: model.agentActivity, now: model.now, model.calendar) == "Used 3 min ago")
        #expect(AgentsSettingsModel.clientMeta(for: terminal, activity: model.agentActivity, now: model.now, model.calendar)
            == "Command line · 1 read, 1 queued this week")
        #expect(AgentsSettingsModel.lastUsed(for: terminal, activity: model.agentActivity, now: model.now, model.calendar) == "Used yesterday")
    }
}
