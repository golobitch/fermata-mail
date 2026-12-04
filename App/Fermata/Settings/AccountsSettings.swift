import FermataCore
import FermataScreens
import SwiftUI

/// The Accounts pane (Accounts.dc.html).
struct AccountsSettings: View {
    @Environment(AppModel.self) private var model
    @Environment(\.colorScheme) private var colorScheme
    @State private var sheet: AddICloudAccountModel?
    @State private var googleSheet: AddGoogleAccountModel?
    /// Google's sign-in page, presented from this window (task 3.5).
    @State private var authenticator = GoogleWebAuthenticator()
    @State private var removing: Account?

    var body: some View {
        @Bindable var model = model
        VStack(alignment: .leading, spacing: 18) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Accounts").font(Theme.settingsTitle)
                Text("One inbox and one calendar across every provider you connect. Pick what each account syncs.")
                    .font(Theme.body).foregroundStyle(Theme.secondary)
            }
            VStack(alignment: .leading, spacing: 6) {
                Text("Connected").font(Theme.labelBold).foregroundStyle(Theme.secondary)
                VStack(spacing: 0) {
                    ForEach(Array(model.accounts.enumerated()), id: \.element.id) { index, account in
                        if index > 0 { Rectangle().fill(Theme.hairline).frame(height: 1) }
                        VStack(alignment: .leading, spacing: 0) {
                            row(colorHex: account.colorHex, label: account.displayName, meta: meta(for: account),
                                detail: AccountsSettingsModel.detail(for: account),
                                status: AccountsSettingsModel.status(for: account, now: model.now, model.calendar)) {
                                Toggle("Mail", isOn: AccountsSettingsModel.switchBinding(model, account.id, \.syncsMail)).toggleStyle(.checkbox)
                                Toggle("Calendar", isOn: AccountsSettingsModel.switchBinding(model, account.id, \.syncsCalendar)).toggleStyle(.checkbox)
                                if let controller = model.syncController {
                                    if AccountsSettingsModel.offersSignInAgain(account) {
                                        Button("Sign in again") {
                                            if account.provider == .google {
                                                googleSheet = addGoogleAccount(controller, signingInAgain: account)
                                            } else {
                                                sheet = AddICloudAccountModel(controller: controller, signingInAgain: account)
                                            }
                                        }
                                    }
                                    Button("Remove") { removing = account }
                                }
                            }
                            if let controller = model.syncController {
                                HStack(spacing: 8) {
                                    Text("Name on sent mail").font(.system(size: 12)).foregroundStyle(Theme.secondary)
                                    SenderNameField(account: account, controller: controller)
                                }
                                // In line with the account's name: the row's padding, colour mark and gap.
                                .padding(.leading, 38)
                                .padding(.bottom, 10)
                            }
                        }
                    }
                    Rectangle().fill(Theme.hairline).frame(height: 1)
                    let local = AccountsSettingsModel.localRow
                    row(colorHex: AccountColours.unknown, label: local.label, meta: local.meta, status: local.status) {
                        Toggle("Calendar", isOn: .constant(true)).toggleStyle(.checkbox).disabled(true)
                    }
                }
                .overlay(RoundedRectangle(cornerRadius: 10).stroke(Theme.hairline))
            }
            VStack(alignment: .leading, spacing: 6) {
                Text("Add an account").font(Theme.labelBold).foregroundStyle(Theme.secondary)
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 220), spacing: 10)], spacing: 10) {
                    ForEach(AccountsSettingsModel.providers, id: \.name) { provider in
                        Button {
                            // Phase 1 adds iCloud and phase 3 Google; the other providers arrive in later phases.
                            guard let controller = model.syncController else { return }
                            switch provider.name {
                            case "Google": googleSheet = addGoogleAccount(controller)
                            case "iCloud": sheet = AddICloudAccountModel(controller: controller)
                            default: break
                            }
                        } label: {
                            HStack(spacing: 11) {
                                Text(provider.mark)
                                    .font(.system(size: 15, weight: .bold))
                                    .frame(width: 34, height: 34)
                                    .background(Theme.sidebar, in: RoundedRectangle(cornerRadius: 8))
                                VStack(alignment: .leading, spacing: 0) {
                                    Text(provider.name).font(.system(size: 13, weight: .semibold))
                                    Text(provider.syncs).font(Theme.label).foregroundStyle(Theme.secondary)
                                    Text(provider.auth).font(Theme.label).foregroundStyle(Theme.secondary)
                                }
                                Spacer(minLength: 0)
                            }
                            .padding(.vertical, 8)
                            .padding(.horizontal, 12)
                            .frame(minHeight: 60)
                            .background(Theme.elevated, in: RoundedRectangle(cornerRadius: 10))
                            .overlay(RoundedRectangle(cornerRadius: 10).stroke(Theme.hairline))
                        }
                        .buttonStyle(.plain)
                        .help(["Google", "iCloud"].contains(provider.name) ? "Add \(provider.name) account…" : "")
                    }
                }
            }
            Spacer(minLength: 0)
            HStack(spacing: 12) {
                Image(systemName: "checkmark.shield").font(.system(size: 15)).foregroundStyle(Theme.accentText)
                Text("Mail and events sync straight between your provider and this Mac. Sign-in tokens live in the macOS Keychain, and nothing passes through a Fermata server.")
                    .font(.system(size: 12)).foregroundStyle(Theme.toolbarIcon)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.vertical, 10)
            .padding(.horizontal, 14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.rail, in: RoundedRectangle(cornerRadius: 10))
        }
        .padding(.vertical, 22)
        .padding(.horizontal, 28)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(WindowAccessor { authenticator.window = $0 })
        .sheet(item: $sheet) { AddICloudAccountSheet(model: $0) }
        .sheet(item: $googleSheet) { AddGoogleAccountSheet(model: $0) }
        .confirmationDialog(
            "Remove \(removing?.address ?? "this account")?", isPresented: removalAsked, titleVisibility: .visible, presenting: removing
        ) { account in
            Button("Remove Account", role: .destructive) {
                Task { try? await model.syncController?.remove(account.id) }
            }
        } message: { _ in
            Text("Its mail is deleted from this Mac, with its password in the Keychain. Nothing changes on the server.")
        }
    }

    /// Task 3.5: Google's page opens from this window, sharing Safari's sign-ins.
    private func addGoogleAccount(_ controller: SyncController, signingInAgain account: Account? = nil) -> AddGoogleAccountModel {
        let authenticator = authenticator
        return AddGoogleAccountModel(controller: controller, client: controller.googleClient, signingInAgain: account) { url, scheme in
            try await authenticator.authorize(url, callbackScheme: scheme)
        }
    }

    private var removalAsked: Binding<Bool> {
        Binding(get: { removing != nil }, set: { if !$0 { removing = nil } })
    }

    /// The provider line, and during the first sync how far it has got.
    private func meta(for account: Account) -> String {
        let meta = AccountsSettingsModel.meta(for: account)
        guard model.syncController != nil,
            let progress = AccountsSettingsModel.progress(
                for: account, messageCount: model.messages.lazy.filter { $0.accountID == account.id }.count)
        else { return meta }
        return "\(meta) · \(progress)"
    }

    private func row<Toggles: View>(colorHex: String, label: String, meta: String, detail: String? = nil, status: String,
                                    @ViewBuilder toggles: () -> Toggles) -> some View {
        HStack(spacing: 12) {
            RoundedRectangle(cornerRadius: 4).fill(Color(account: colorHex, in: Appearance(colorScheme))).frame(width: 12, height: 12)
            VStack(alignment: .leading, spacing: 0) {
                Text(label).font(.system(size: 13, weight: .semibold))
                Text(meta).font(.system(size: 12)).foregroundStyle(Theme.secondary)
                if let detail {
                    Text(detail).font(.system(size: 12)).foregroundStyle(Theme.secondary).fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 0)
            HStack(spacing: 14) { toggles() }.font(.system(size: 12))
            Text(status).font(Theme.label).foregroundStyle(Theme.secondary).frame(width: 96, alignment: .trailing)
        }
        .padding(.vertical, 9)
        .padding(.horizontal, 14)
    }
}

/// The name on mail sent from one account (owner's decision, 2026-12-02). Saved when the
/// field is submitted or loses focus; left empty, mail goes out from the bare address.
private struct SenderNameField: View {
    let account: Account
    let controller: SyncController
    @State private var text: String
    @FocusState private var focused: Bool

    init(account: Account, controller: SyncController) {
        self.account = account
        self.controller = controller
        _text = State(initialValue: account.senderName ?? "")
    }

    var body: some View {
        TextField("Name on sent mail", text: $text, prompt: Text("Your name"))
            .labelsHidden()
            .textFieldStyle(.roundedBorder)
            .font(.system(size: 12))
            .frame(width: 200)
            .focused($focused)
            .onSubmit(save)
            .onChange(of: focused) { _, isFocused in
                if !isFocused { save() }
            }
            .onDisappear(perform: save)
    }

    private func save() {
        guard text.trimmingCharacters(in: .whitespacesAndNewlines) != (account.senderName ?? "") else { return }
        controller.setSenderName(text, for: account.id)
    }
}
