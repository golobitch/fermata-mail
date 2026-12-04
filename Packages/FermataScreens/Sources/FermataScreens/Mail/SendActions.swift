import FermataCore
import Foundation

/// Undo, Edit and Send now on the send banner and in the Outbox, and Open Draft on the failure
/// notice, all through the send desk (spec section 14). Each acts on the send the person sees,
/// which the view names.
public struct SendActions {
    public let model: AppModel

    public init(model: AppModel) {
        self.model = model
    }

    /// Undo, and Undo Send (⌘Z) on the banner: on the send it shows, even when that send's 0:00
    /// has just passed. The draft goes back to Drafts, or the line says the message was already
    /// sent. No window opens.
    public func undo(_ id: OutboxAction.ID) {
        model.sendDesk.undo(id)
    }

    /// Edit, and Open Draft (owner's answer 4): the draft whose Compose window to open. The send
    /// is taken back first, unless it failed; `nil` when it had begun to go.
    public func edit(_ id: OutboxAction.ID) -> Draft.ID? {
        guard case .editing(let draftID) = model.sendDesk.edit(id) else { return nil }
        return draftID
    }

    /// A draft about to open in Compose from elsewhere, such as Edit Draft on its copy in Drafts
    /// (R23): the draft to open, or `nil`. A draft a send still reads opens only if Edit takes
    /// the send back first; when the send has begun to go, nothing opens and the desk's line
    /// says so.
    public func draftToOpen(_ draftID: Draft.ID) -> Draft.ID? {
        guard let send = model.sendDesk.send(forDraft: draftID) else { return draftID }
        return edit(send.id)
    }

    /// Send now, at the desk's clock.
    public func sendNow(_ id: OutboxAction.ID) {
        let desk = model.sendDesk
        desk.sendNow(id, at: desk.now())
    }

    /// A failed send's Dismiss in the Outbox: that send's failure goes, as the notice's Dismiss
    /// does for the first.
    public func dismiss(_ id: OutboxAction.ID) {
        MailActions(model: model).dismissFailure(id)
    }

    /// An Outbox pane's button, on the send it is drawn for. Edit and Open Draft give the draft
    /// whose Compose window to open. Open Draft gives one only while the draft is there, as the
    /// failure notice checks: in store mode a missing draft would open a new message.
    public func perform(_ action: OutboxRow.Action, on id: OutboxAction.ID) -> Draft.ID? {
        switch action {
        case .undo: undo(id)
        case .edit: return edit(id)
        case .openDraft:
            guard let send = model.sendDesk.sends.first(where: { $0.id == id }), OutboxDraft.exists(send.draftID, model: model) else {
                return nil
            }
            return edit(id)
        case .sendNow: sendNow(id)
        case .dismiss: dismiss(id)
        }
        return nil
    }

    /// The Outbox, at its first row, as Outbox.dc.html shows it: the sidebar's favourite, and
    /// "N more waiting" on the banner (R15). The banner then hides.
    public func openOutbox() {
        _ = model.navigator.follow(.mailbox(.outbox))
        model.navigator.selectedSendID = model.sendDesk.sends.first?.id
    }
}
