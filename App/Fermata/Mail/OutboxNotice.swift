import FermataCore
import FermataScreens
import SwiftUI

/// An action that failed for good, at the foot of the message list (task 2.2).
enum OutboxNotice {
    /// The failed or stalled send whose draft Open Draft opens again (final review I5), while
    /// its draft is there.
    static func sendToReopen(_ model: AppModel) -> OutboxAction.ID? {
        for action in model.failedActions.prefix(1) + model.stalledSends.prefix(1) {
            if case .send(let draftID) = action.kind, model.syncController?.draft(draftID) != nil { return action.id }
        }
        return nil
    }

    /// "Couldn't archive “Subject”: reason", for the first failure; `nil` when there is none.
    static func text(for model: AppModel) -> String? {
        guard let action = model.failedActions.first, case .failed(let reason) = action.state else {
            // Final review I3: a send that keeps failing says so while it is still being tried.
            guard let stalled = model.stalledSends.first, case .send(let draftID) = stalled.kind else { return nil }
            let subject = model.syncController?.draft(draftID)?.subject ?? ""
            return "Couldn't send “\(subject.isEmpty ? "(No subject)" : subject)” yet. Fermata keeps trying."
        }
        if case .send(let draftID) = action.kind {
            let subject = model.syncController?.draft(draftID)?.subject ?? ""
            return "Couldn't send “\(subject.isEmpty ? "(No subject)" : subject)”: \(reason)"
        }
        switch action.kind {
        case .saveDraft, .deleteDraft: return "Couldn't update Drafts on the server: \(reason)"
        default: break
        }
        let (verb, ids): (String, [Message.ID]) = switch action.kind {
        case .archive(let ids): ("archive", ids)
        case .delete(let ids): ("delete", ids)
        case .flag(let ids, let flagged): (flagged ? "flag" : "unflag", ids)
        case .markRead(let ids, let read): (read ? "mark as read" : "mark as unread", ids)
        case .move(let ids, _): ("move", ids)
        case .snooze(let ids, _): ("snooze", ids)
        case .send, .saveDraft, .deleteDraft, .rsvp, .upsertEvent, .unsubscribe: ("complete", [])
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
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        if let text = OutboxNotice.text(for: model) {
            HStack(spacing: 10) {
                Text(text).font(Theme.label).foregroundStyle(Theme.text).lineLimit(2)
                Spacer(minLength: 0)
                if let sendID = OutboxNotice.sendToReopen(model) {
                    // Owner's answer 4: the same Edit as the banner's, so a send still being
                    // tried is taken back before its draft opens.
                    Button("Open Draft") {
                        if let draftID = SendActions(model: model).edit(sendID) { openWindow(id: WindowID.compose, value: draftID) }
                    }
                }
                if !model.failedActions.isEmpty {
                    Button("Dismiss") { MailActions(model: model).dismissFailure() }
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .background(Theme.sidebar)
            .overlay(alignment: .top) { Rectangle().fill(Theme.hairline).frame(height: 1) }
        }
    }
}
