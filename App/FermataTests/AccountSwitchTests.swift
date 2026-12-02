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
