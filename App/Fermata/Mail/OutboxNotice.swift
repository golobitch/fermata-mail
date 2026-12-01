import FermataCore
import SwiftUI

/// An action that failed for good, at the foot of the message list (task 2.2).
enum OutboxNotice {
    /// "Couldn't archive “Subject”: reason", for the first failure; `nil` when there is none.
    static func text(for model: AppModel) -> String? {
        guard let action = model.failedActions.first, case .failed(let reason) = action.state else { return nil }
        let (verb, ids): (String, [Message.ID]) = switch action.kind {
        case .archive(let ids): ("archive", ids)
        case .delete(let ids): ("delete", ids)
        case .flag(let ids, let flagged): (flagged ? "flag" : "unflag", ids)
        case .markRead(let ids, let read): (read ? "mark as read" : "mark as unread", ids)
        case .move(let ids, _): ("move", ids)
        case .snooze(let ids, _): ("snooze", ids)
        case .send, .saveDraft, .rsvp, .upsertEvent, .unsubscribe: ("complete", [])
        }
        let what: String
        if ids.count == 1, let message = model.messages.first(where: { $0.id == ids[0] }) {
            what = "“\(message.subject.isEmpty ? "(No subject)" : message.subject)”"
        } else if ids.isEmpty {
            what = "an action"
        } else {
            what = "\(ids.count) messages"
        }
        return "Couldn't \(verb) \(what): \(reason)"
    }
}

struct OutboxNoticeBar: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        if let text = OutboxNotice.text(for: model) {
            HStack(spacing: 10) {
                Text(text).font(Theme.label).foregroundStyle(Theme.text).lineLimit(2)
                Spacer(minLength: 0)
                Button("Dismiss") { MailActions(model: model).dismissFailure() }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .background(Theme.sidebar)
            .overlay(alignment: .top) { Rectangle().fill(Theme.hairline).frame(height: 1) }
        }
    }
}
