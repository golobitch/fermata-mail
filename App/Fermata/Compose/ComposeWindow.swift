import AppKit
import FermataCore
import FermataScreens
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
                Theme.content
            }
        }
        .onAppear {
            if compose == nil { compose = ComposeModel.open(draftID: draftID, model: model) }
        }
        .onDisappear { compose?.close() }
        .task(id: compose?.draftID) { await compose?.attachForwardedFiles() }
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
                    if let problem = compose.sendProblem {
                        Text(problem).font(Theme.label).foregroundStyle(Theme.errorText)
                    }
                    Button {
                        if compose.send() { dismiss() }
                    } label: { sendLabel }
                    .buttonStyle(.plain)
                    .keyboardShortcut(for: "Send")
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
            if !compose.attachments.isEmpty { attachmentChips(compose) }

            HStack(spacing: 6) {
                footerTool("Attach", "paperclip", isOn: false) { if compose.isStoreDraft { pickFiles(compose) } }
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
        .background(Theme.content)
        .dropDestination(for: URL.self) { urls, _ in
            guard compose.isStoreDraft else { return false }
            for url in urls where url.isFileURL { try? compose.attach(url) }
            return true
        }
    }

    /// Task 2.5c: each attached file with its size, a × to remove it, and the size warning.
    private func attachmentChips(_ compose: ComposeModel) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            FlowLayout(spacing: 6, rowSpacing: 6) {
                ForEach(compose.attachments) { attachment in
                    HStack(spacing: 6) {
                        Image(systemName: "paperclip").font(.system(size: 11)).foregroundStyle(Theme.secondary)
                        Text(attachment.filename).font(Theme.body).lineLimit(1)
                        Text(ByteCountFormatter.string(fromByteCount: Int64(attachment.byteCount), countStyle: .file))
                            .font(Theme.label).foregroundStyle(Theme.secondary)
                        Button {
                            compose.removeAttachment(attachment.id)
                        } label: {
                            Image(systemName: "xmark").font(.system(size: 9, weight: .semibold)).foregroundStyle(Theme.secondary)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Remove \(attachment.filename)")
                    }
                    .padding(.horizontal, 9)
                    .frame(height: 26)
                    .background(Theme.field, in: RoundedRectangle(cornerRadius: 6))
                }
            }
            if let warning = compose.sizeWarning {
                Text(warning).font(Theme.label).foregroundStyle(Theme.errorText)
            }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func pickFiles(_ compose: ComposeModel) {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = false
        panel.prompt = "Attach"
        guard panel.runModal() == .OK else { return }
        for url in panel.urls { try? compose.attach(url) }
    }

    private var discardLabel: some View {
        Text("Discard").font(Theme.body).foregroundStyle(Theme.toolbarIcon).padding(.horizontal, 10).frame(height: 28)
    }

    private var sendLabel: some View {
        Label("Send", systemImage: "paperplane")
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(Theme.onAccent)
            .padding(.horizontal, 14)
            .frame(height: 28)
            .background(Theme.accent, in: RoundedRectangle(cornerRadius: 7))
    }

    private func footerTool(_ title: String, _ icon: String, isOn: Bool, action: @escaping () -> Void = {}) -> some View {
        Button(action: action) {
            Label(title, systemImage: icon)
                .font(Theme.body)
                .foregroundStyle(Theme.text)
                .padding(.horizontal, 10)
                .frame(height: 28)
                .background(isOn ? Theme.pressed : Theme.elevated, in: RoundedRectangle(cornerRadius: 7))
                .overlay(RoundedRectangle(cornerRadius: 7).stroke(isOn ? Theme.dashed : Theme.control))
        }
        .buttonStyle(.plain)
    }
}
