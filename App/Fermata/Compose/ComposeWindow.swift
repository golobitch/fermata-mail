import FermataCore
import SwiftUI

/// The Compose window, 760 x 700 (Compose.dc.html). In store mode it edits the draft it was
/// opened with (task 2.5b); in fixture mode, phase 0's fixture draft.
struct ComposeWindow: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let draftID: UUID?
    @State private var compose: ComposeModel?

    var body: some View {
        Group {
            if let compose {
                content(compose)
            } else {
                Color.white
            }
        }
        .onAppear {
            if compose == nil { compose = ComposeModel.open(draftID: draftID, model: model) }
        }
        .onDisappear { compose?.close() }
        .frame(minWidth: 600, minHeight: 500)
        .ignoresSafeArea()
    }

    private func content(_ compose: ComposeModel) -> some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                Color.clear.frame(width: 64)
                Spacer()
                Text(compose.subject.isEmpty ? "New message" : compose.subject)
                    .font(.system(size: 13, weight: .semibold))
                    .lineLimit(1)
                Spacer()
                if compose.isStoreDraft {
                    Button {
                        compose.discard()
                        dismiss()
                    } label: { discardLabel }
                    .buttonStyle(.plain)
                    Button {
                        compose.send()
                        dismiss()
                    } label: { sendLabel }
                    .buttonStyle(.plain)
                    .keyboardShortcut("d", modifiers: [.command, .shift])
                } else {
                    LinkButton(link: .closeCompose) { discardLabel }
                    LinkButton(link: .closeCompose) { sendLabel }
                }
            }
            .padding(.leading, 16)
            .padding(.trailing, 14)
            .frame(height: Theme.headerHeight)
            .background(Theme.rail)
            .overlay(alignment: .bottom) { Rectangle().fill(Theme.hairline).frame(height: 1) }

            ComposeFields(compose: compose)
            ComposeEditor(compose: compose)
                .padding(.horizontal, 4)
                .frame(maxHeight: .infinity)

            HStack(spacing: 6) {
                footerTool("Attach", "paperclip", isOn: false)
                footerTool("Free times", "calendar", isOn: true)
                footerTool("Signature", "signature", isOn: false)
                Spacer()
                Text(compose.footerNote).font(Theme.label).foregroundStyle(Theme.secondary)
            }
            .padding(.vertical, 10)
            .padding(.horizontal, 14)
            .background(Theme.rail)
            .overlay(alignment: .top) { Rectangle().fill(Theme.hairline).frame(height: 1) }
        }
        .foregroundStyle(Theme.text)
        .background(.white)
    }

    private var discardLabel: some View {
        Text("Discard").font(Theme.body).foregroundStyle(Theme.toolbarIcon).padding(.horizontal, 10).frame(height: 28)
    }

    private var sendLabel: some View {
        Label("Send", systemImage: "paperplane")
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(.white)
            .padding(.horizontal, 14)
            .frame(height: 28)
            .background(Theme.accent, in: RoundedRectangle(cornerRadius: 7))
    }

    private func footerTool(_ title: String, _ icon: String, isOn: Bool) -> some View {
        Button {} label: {
            Label(title, systemImage: icon)
                .font(Theme.body)
                .foregroundStyle(Theme.text)
                .padding(.horizontal, 10)
                .frame(height: 28)
                .background(isOn ? Color(hex: "#E4E4EA") : .white, in: RoundedRectangle(cornerRadius: 7))
                .overlay(RoundedRectangle(cornerRadius: 7).stroke(isOn ? Theme.dashed : Theme.control))
        }
        .buttonStyle(.plain)
    }
}
