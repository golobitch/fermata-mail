import FermataCore
import FermataScreens
import SwiftUI

/// From, To and Subject rows, 40 pt high with a 56 pt label column (Compose.dc.html). In
/// store mode (task 2.5c) the address rows take typed addresses and suggest people from past
/// mail, and "Cc Bcc" opens those rows.
struct ComposeFields: View {
    @Environment(AppModel.self) private var model
    @Environment(\.colorScheme) private var colorScheme
    @Bindable var compose: ComposeModel
    @State private var showsCopies = false

    var body: some View {
        VStack(spacing: 0) {
            row("From") {
                RoundedRectangle(cornerRadius: 3)
                    .fill(Color(account: compose.fromOptions.first { $0.id == compose.fromAccountID }?.colorHex ?? AccountColours.unknown,
                                in: Appearance(colorScheme)))
                    .frame(width: 9, height: 9)
                Picker("From", selection: $compose.fromAccountID) {
                    ForEach(compose.fromOptions) { option in
                        Text(option.label).tag(option.id)
                    }
                }
                .labelsHidden()
                .pickerStyle(.menu)
                .buttonStyle(.borderless)
                .fixedSize()
                Spacer()
            }
            row("To") {
                AddressField(addresses: $compose.to, typed: $compose.pendingTo, editable: compose.isStoreDraft, model: model)
                Spacer(minLength: 0)
                if !showsCopies {
                    Button("Cc Bcc") { showsCopies = true }
                        .buttonStyle(.plain)
                        .font(Theme.body)
                        .foregroundStyle(Theme.secondary)
                }
            }
            if showsCopies || !compose.cc.isEmpty || !compose.bcc.isEmpty {
                row("Cc") { AddressField(addresses: $compose.cc, typed: $compose.pendingCc, editable: compose.isStoreDraft, model: model) }
                row("Bcc") { AddressField(addresses: $compose.bcc, typed: $compose.pendingBcc, editable: compose.isStoreDraft, model: model) }
            }
            row("Subject") {
                TextField("Subject", text: $compose.subject)
                    .textFieldStyle(.plain)
                    .font(.system(size: 13, weight: .semibold))
            }
        }
        .padding(.horizontal, 20)
    }

    private func row<Content: View>(_ label: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Text(label).font(Theme.body).foregroundStyle(Theme.secondary).frame(width: 56, alignment: .leading)
                content()
            }
            .frame(minHeight: 40)
            Rectangle().fill(Theme.sidebar).frame(height: 1)
        }
    }
}

/// Chips for the addresses, then a field: Return or a comma adds what was typed, or the first
/// suggestion; a chip's × removes it.
private struct AddressField: View {
    @Binding var addresses: [EmailAddress]
    @Binding var typed: String
    let editable: Bool
    let model: AppModel

    private var suggestions: [EmailAddress] {
        guard editable, !typed.isEmpty else { return [] }
        let taken = Set(addresses.map { $0.address.lowercased() })
        return RecipientSuggestions.current(model).suggestions(for: typed).filter { !taken.contains($0.address.lowercased()) }
    }

    var body: some View {
        FlowLayout(spacing: 6, rowSpacing: 6) {
            ForEach(addresses, id: \.address) { person in
                HStack(spacing: 4) {
                    Text(person.name ?? person.address).font(Theme.body)
                    if editable {
                        Button {
                            addresses.removeAll { $0.address == person.address }
                        } label: {
                            Image(systemName: "xmark").font(.system(size: 9, weight: .semibold)).foregroundStyle(Theme.secondary)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Remove \(person.name ?? person.address)")
                    }
                }
                .padding(.horizontal, 9)
                .frame(height: 24)
                .background(Theme.field, in: Capsule())
                .help(person.address)
            }
            TextField("Add people", text: $typed)
                .textFieldStyle(.plain)
                .font(Theme.body)
                .frame(width: 160, height: 24)
                .disabled(!editable)
                .onSubmit(add)
                .onChange(of: typed) { _, text in if text.hasSuffix(",") { add() } }
                .popover(isPresented: .constant(!suggestions.isEmpty), arrowEdge: .bottom) {
                    VStack(alignment: .leading, spacing: 2) {
                        ForEach(suggestions, id: \.address) { person in
                            Button {
                                append(person)
                            } label: {
                                VStack(alignment: .leading, spacing: 0) {
                                    Text(person.name ?? person.address).font(Theme.body)
                                    if person.name != nil { Text(person.address).font(Theme.label).foregroundStyle(Theme.secondary) }
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 4)
                        }
                    }
                    .padding(.vertical, 6)
                    .frame(width: 280)
                }
        }
        .padding(.vertical, 5)
    }

    private func add() {
        let text = typed.trimmingCharacters(in: CharacterSet(charactersIn: ", "))
        if let person = RecipientParser.parse(text) ?? suggestions.first {
            append(person)
        }
    }

    private func append(_ person: EmailAddress) {
        if !addresses.contains(where: { $0.address.lowercased() == person.address.lowercased() }) { addresses.append(person) }
        typed = ""
    }
}
