import FermataCore
import Foundation

/// The Mail screen's actions on messages (task 2.2). Each writes to the outbox, and the list
/// shows the result at once: the store's snapshot lays pending actions over the synced state.
/// Fixture mode has no outbox, so they do nothing there.
struct MailActions {
    let model: AppModel

    var selection: [Message.ID] { model.navigator.selectedMessageID.map { [$0] } ?? [] }

    func archive(_ ids: [Message.ID]) { perform(ids) { .archive(messageIDs: $0) } }
    func delete(_ ids: [Message.ID]) { perform(ids) { .delete(messageIDs: $0) } }
    func setFlagged(_ flagged: Bool, _ ids: [Message.ID]) { perform(ids) { .flag(messageIDs: $0, isFlagged: flagged) } }
    func setRead(_ read: Bool, _ ids: [Message.ID]) { perform(ids) { .markRead(messageIDs: $0, isRead: read) } }

    func archiveSelection() { archive(selection) }
    func deleteSelection() { delete(selection) }

    /// Flags the selection, or unflags it when every selected message is flagged.
    func toggleFlag() {
        let ids = selection
        setFlagged(!ids.allSatisfy { message($0)?.isFlagged == true }, ids)
    }

    /// Marks the selection read, or unread when every selected message is read.
    func toggleRead() {
        let ids = selection
        setRead(!ids.allSatisfy { message($0)?.isRead == true }, ids)
    }

    /// Task 2.4 (answer 2): local only, a record in the store; no server change.
    func snooze(_ ids: [Message.ID], until: Date) {
        guard !ids.isEmpty else { return }
        model.syncController?.snooze(ids, until: until)
    }

    func snoozeSelection(until: Date) { snooze(selection, until: until) }

    /// Plan call 5: a message the reading pane shows is marked read, as Apple Mail does. A
    /// snoozed message that has come back leaves the top of its inbox once opened (task 2.4).
    func markShown(_ id: Message.ID) {
        model.syncController?.clearReturnedSnooze(of: id)
        guard message(id)?.isRead == false else { return }
        setRead(true, [id])
    }

    /// Clears the failure the notice shows.
    func dismissFailure() {
        guard let action = model.failedActions.first else { return }
        model.syncController?.dismissFailure(action.id)
    }

    private func message(_ id: Message.ID) -> Message? {
        model.messages.first { $0.id == id }
    }

    /// One action per account, in the order the messages were given.
    private func perform(_ ids: [Message.ID], _ kind: ([Message.ID]) -> OutboxAction.Kind) {
        guard let controller = model.syncController, !ids.isEmpty else { return }
        var accounts: [Account.ID] = []
        var byAccount: [Account.ID: [Message.ID]] = [:]
        for id in ids {
            guard let account = message(id)?.accountID else { continue }
            if byAccount[account] == nil { accounts.append(account) }
            byAccount[account, default: []].append(id)
        }
        for account in accounts {
            controller.perform(kind(byAccount[account] ?? []), account: account)
        }
    }
}
