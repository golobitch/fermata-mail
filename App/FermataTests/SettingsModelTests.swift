import FermataCore
import Testing
import SwiftUI
@testable import Fermata
@testable import FermataScreens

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
