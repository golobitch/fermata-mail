import FermataCore
import Foundation

/// Fixture mode's outbox (plan call 15): Undo, Edit and Send now act on `model.outbox`, so
/// `-fixtures` clicks and snapshots behave. There, an agent's draft is a fixture message.
final class FixtureSendLedger: SendLedger {
    private weak var model: AppModel?

    init(model: AppModel) {
        self.model = model
    }

    /// The fixture outbox's sends at the fixture instant: approved or the person's own, waiting
    /// in the order they fall due, then failed.
    static func sends(in model: AppModel) -> [WaitingSend] {
        let sends = model.outbox.filter { action in
            if case .send = action.kind { !action.isAwaitingApproval } else { false }
        }
        let waiting = sends.filter { if case .failed = $0.state { false } else { true } }
            .enumerated()
            .sorted { ($0.element.notBefore ?? .distantPast, $0.offset) < ($1.element.notBefore ?? .distantPast, $1.offset) }
            .map(\.element)
        let failed = sends.filter { if case .failed = $0.state { true } else { false } }
        return (waiting + failed).compactMap { action in
            guard case .send(let draftID) = action.kind else { return nil }
            let draft = model.messages.first { $0.id == draftID }
            return WaitingSend(action, subject: draft?.subject ?? "", recipients: (draft.map { $0.to + $0.cc }) ?? [], at: model.now)
        }
    }

    func withdraw(_ id: OutboxAction.ID) -> SendWithdrawal {
        take(id) { $0.state == .queued && $0.attempts == 0 }
    }

    func withdrawRetry(_ id: OutboxAction.ID) -> SendWithdrawal {
        take(id) { $0.state == .queued }
    }

    /// Nothing sends in fixture mode: the send simply goes, as if the runner had sent it.
    func sendNow(_ id: OutboxAction.ID, at now: Date) -> Bool {
        if case .withdrawn = withdraw(id) { return true }
        return false
    }

    /// The fixture draft stays among the fixture messages.
    func saveToDrafts(_ draft: Draft.ID) {}

    /// Removes the send when `allowed`, as the store's one write does.
    private func take(_ id: OutboxAction.ID, when allowed: (OutboxAction) -> Bool) -> SendWithdrawal {
        guard let model, let index = model.outbox.firstIndex(where: { $0.id == id }),
              case .send(let draftID) = model.outbox[index].kind else { return .missing }
        guard allowed(model.outbox[index]) else { return .started }
        model.outbox.remove(at: index)
        return .withdrawn(draftID: draftID)
    }
}
