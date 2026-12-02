import FermataCore
import FermataScreens
import SwiftUI

/// Whether a message's remote images load (task 2.7): the person loaded them for this message,
/// or its sender is on the allow list and the message passed authentication, so a forged From
/// can't use a listed sender's place (plan call 9, final review I1).
enum RemoteContentDecision {
    static func mode(for message: Message, model: AppModel) -> RemoteContent {
        if model.loadedRemoteContent.contains(message.id) { return .allowed }
        guard message.authentication == .pass else { return .blocked }
        let listed = Set(model.remoteContentSenders.map { $0.lowercased() })
        return listed.contains(message.from.address.lowercased()) ? .allowed : .blocked
    }

    /// "Always for this sender" is offered only when the sender passed authentication, so a
    /// forged From can't use someone else's place on the list (plan call 9).
    static func offersAlways(for message: Message) -> Bool {
        message.authentication == .pass
    }

    /// Whether the body refers to anything remote that the policy holds back.
    static func hasRemoteContent(_ html: String) -> Bool {
        html.range(of: #"(src|background|poster)\s*=\s*["']?\s*https?://|url\(\s*["']?\s*https?://"#,
                   options: [.regularExpression, .caseInsensitive]) != nil
    }
}

/// "Remote content is blocked to protect your privacy." above a body that has some.
struct RemoteContentBar: View {
    @Environment(AppModel.self) private var model
    let message: Message

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "eye.slash").foregroundStyle(Theme.secondary)
            Text("Remote content is blocked to protect your privacy.").font(Theme.label)
            Spacer(minLength: 0)
            Button("Load remote content") { model.loadedRemoteContent.insert(message.id) }
                .keyboardShortcut(for: "Load Remote Content")
            if RemoteContentDecision.offersAlways(for: message) {
                Button("Always for this sender") { model.syncController?.allowRemoteContent(from: message.from.address) }
            }
        }
        .padding(.horizontal, 12)
        .frame(height: 34)
        .background(Theme.sidebar, in: RoundedRectangle(cornerRadius: 8))
    }
}
