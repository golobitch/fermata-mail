import FermataCore
import FermataScreens
import SwiftUI

extension AccountsSettingsModel {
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
}
