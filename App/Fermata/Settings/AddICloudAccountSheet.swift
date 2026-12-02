import FermataCore
import FermataScreens
import SwiftUI

/// Add iCloud account (task 1.9): an address and an app-specific password, checked with iCloud
/// before anything is saved.
struct AddICloudAccountSheet: View {
    typealias Copy = AddICloudAccountModel.Copy

    @Bindable var model: AddICloudAccountModel
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(model.signingInAgain == nil ? Copy.title : Copy.signInAgainTitle).font(.system(size: 17, weight: .bold))
            VStack(alignment: .leading, spacing: 10) {
                field(Copy.addressField) {
                    TextField(Copy.addressField, text: $model.address, prompt: Text("name@icloud.com"))
                        .textContentType(.username)
                        .disabled(model.signingInAgain != nil)
                }
                field(Copy.passwordField) {
                    SecureField(Copy.passwordField, text: $model.password, prompt: Text("xxxx-xxxx-xxxx-xxxx"))
                        .textContentType(.password)
                }
                if let warning = model.passwordWarning {
                    note(warning, foreground: Theme.warningText, background: Theme.warningBackground)
                }
            }
            .textFieldStyle(.roundedBorder)
            .labelsHidden()
            HStack(alignment: .top, spacing: 12) {
                Text(Copy.help).font(.system(size: 12)).foregroundStyle(Theme.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Button(Copy.openAccountPage) { openURL(AddICloudAccountModel.accountPage) }
            }
            if case .failed(let message) = model.state {
                note(message, foreground: Theme.badText, background: Theme.badBackground)
            }
            HStack {
                if model.state == .checking { ProgressView().controlSize(.small) }
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction)
                Button(model.signingInAgain == nil ? "Add Account" : "Sign In") { Task { await model.submit() } }
                    .keyboardShortcut(.defaultAction)
                    .disabled(!model.canSubmit)
            }
        }
        .font(Theme.body)
        .padding(22)
        .frame(width: 460)
        .onChange(of: model.state) { _, state in
            if case .added = state { dismiss() }
        }
    }

    private func field<Content: View>(_ label: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label).font(Theme.labelBold).foregroundStyle(Theme.secondary)
            content()
        }
    }

    private func note(_ text: String, foreground: Color, background: Color) -> some View {
        Text(text).font(.system(size: 12)).foregroundStyle(foreground)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.vertical, 7)
            .padding(.horizontal, 10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(background, in: RoundedRectangle(cornerRadius: 8))
    }
}
