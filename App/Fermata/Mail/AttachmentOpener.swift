import AppKit
import FermataCore
import FermataScreens
import FermataSync
import SwiftUI

/// Opens a received attachment with the default app, fetching it first if it isn't on disk yet
/// (task 2.8, spec section 5: "downloaded on first open").
struct AttachmentOpener {
    let download: (FermataCore.Attachment) async throws -> URL
    let open: (URL) -> Void

    /// What went wrong, in words for the person; `nil` once it opened.
    func open(_ attachment: FermataCore.Attachment) async -> String? {
        do {
            open(try await download(attachment))
            return nil
        } catch BackendError.permanent {
            return "“\(attachment.filename)” is no longer on the server."
        } catch {
            return "Connect to the internet to open “\(attachment.filename)” for the first time."
        }
    }

    /// Saves a copy where the person chooses.
    func save(_ attachment: FermataCore.Attachment) async -> String? {
        do {
            let file = try await download(attachment)
            let panel = NSSavePanel()
            panel.nameFieldStringValue = file.lastPathComponent
            guard panel.runModal() == .OK, let target = panel.url else { return nil }
            if FileManager.default.fileExists(atPath: target.path) { try FileManager.default.removeItem(at: target) }
            try FileManager.default.copyItem(at: file, to: target)
            return nil
        } catch BackendError.permanent {
            return "“\(attachment.filename)” is no longer on the server."
        } catch {
            return "Connect to the internet to open “\(attachment.filename)” for the first time."
        }
    }

    static func live(_ model: AppModel) -> AttachmentOpener? {
        guard let controller = model.syncController else { return nil }
        return AttachmentOpener(download: { try await controller.download($0) }, open: { NSWorkspace.shared.open($0) })
    }
}

/// The message's attachments under its body: click to open, or Save Attachment… from the menu.
struct AttachmentChips: View {
    @Environment(AppModel.self) private var model
    let messageID: Message.ID
    @State private var problem: String?

    var body: some View {
        let attachments = model.attachments.filter { $0.messageID == messageID }
        if !attachments.isEmpty, let opener = AttachmentOpener.live(model) {
            VStack(alignment: .leading, spacing: 6) {
                FlowLayout(spacing: 6, rowSpacing: 6) {
                    ForEach(attachments) { attachment in
                        Button {
                            Task { problem = await opener.open(attachment) }
                        } label: {
                            HStack(spacing: 6) {
                                Image(systemName: "paperclip").font(.system(size: 11)).foregroundStyle(Theme.secondary)
                                Text(attachment.filename).font(Theme.body).lineLimit(1)
                                Text(ByteCountFormatter.string(fromByteCount: Int64(attachment.byteCount), countStyle: .file))
                                    .font(Theme.label).foregroundStyle(Theme.secondary)
                            }
                            .padding(.horizontal, 9)
                            .frame(height: 26)
                            .background(Theme.field, in: RoundedRectangle(cornerRadius: 6))
                        }
                        .buttonStyle(.plain)
                        .contextMenu {
                            Button("Open") { Task { problem = await opener.open(attachment) } }
                            Button("Save Attachment…") { Task { problem = await opener.save(attachment) } }
                        }
                    }
                }
                if let problem { Text(problem).font(Theme.label).foregroundStyle(Color(hex: "#B3261E")) }
            }
        }
    }
}
