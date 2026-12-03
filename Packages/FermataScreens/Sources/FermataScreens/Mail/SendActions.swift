import FermataCore
import Foundation

/// Undo, Edit and Send now on the send banner, and Open Draft on the failure notice, all through
/// the send desk (spec section 14). Each acts on the send the person sees, which the view names.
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

    /// Send now, at the desk's clock.
    public func sendNow(_ id: OutboxAction.ID) {
        let desk = model.sendDesk
        desk.sendNow(id, at: desk.now())
    }
}
