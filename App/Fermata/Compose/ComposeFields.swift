import FermataCore
import SwiftUI

/// From, To and Subject rows, 40 pt high with a 56 pt label column (Compose.dc.html).
struct ComposeFields: View {
    @Bindable var compose: ComposeModel
    @State private var newRecipient = ""

    var body: some View {
        VStack(spacing: 0) {
            row("From") {
                RoundedRectangle(cornerRadius: 3)
                    .fill(Color(hex: compose.fromOptions.first { $0.id == compose.fromAccountID }?.colorHex ?? "#5E5E63"))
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
                FlowLayout(spacing: 6, rowSpacing: 6) {
                    ForEach(compose.to, id: \.address) { person in
                        Text(person.name ?? person.address)
                            .font(Theme.body)
                            .padding(.horizontal, 9)
                            .frame(height: 24)
                            .background(Theme.field, in: Capsule())
                    }
                    TextField("Add people", text: $newRecipient)
                        .textFieldStyle(.plain)
                        .font(Theme.body)
                        .frame(width: 120, height: 24)
                }
                .padding(.vertical, 5)
                Spacer(minLength: 0)
                Button("Cc Bcc") {}
                    .buttonStyle(.plain)
                    .font(Theme.body)
                    .foregroundStyle(Theme.secondary)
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
