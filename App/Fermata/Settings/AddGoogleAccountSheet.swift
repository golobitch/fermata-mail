import FermataCore
import FermataScreens
import SwiftUI

/// Add Google account (task 3.5): Google's own page asks for the permissions, and the sheet says
/// how it went. Also signs an account in again, when Google has refused its stored sign-in.
struct AddGoogleAccountSheet: View {
    typealias Copy = AddGoogleAccountModel.Copy

    let model: AddGoogleAccountModel
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 2) {
                Text(model.signingInAgain == nil ? Copy.title : Copy.signInAgainTitle).font(.system(size: 17, weight: .bold))
                if let account = model.signingInAgain {
                    Text(account.address).foregroundStyle(Theme.secondary)
                }
            }
            Text(Copy.help).font(.system(size: 12)).foregroundStyle(Theme.secondary)
                .fixedSize(horizontal: false, vertical: true)
            if case .failed(let message) = model.state {
                Text(message).font(.system(size: 12)).foregroundStyle(Theme.badText)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.vertical, 7)
                    .padding(.horizontal, 10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Theme.badBackground, in: RoundedRectangle(cornerRadius: 8))
            }
            HStack {
                if model.state == .signingIn { ProgressView().controlSize(.small) }
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction)
                Button(Copy.signIn) { Task { await model.signIn() } }
                    .keyboardShortcut(.defaultAction)
                    .disabled(!model.canSignIn)
            }
        }
        .font(Theme.body)
        .padding(22)
        .frame(width: 460)
        .onChange(of: model.state) { _, state in
            if case .added = state { dismiss() }
        }
    }
}
