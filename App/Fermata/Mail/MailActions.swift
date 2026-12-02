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

    // MARK: Compose (task 2.5b)

    /// A reply to the selected message, saved as a draft; its ID, for the Compose window.
    func startReply(all: Bool) -> Draft.ID? {
        guard let controller = model.syncController, let id = selection.first, let message = message(id),
            let account = model.accounts.first(where: { $0.id == message.accountID })
        else { return nil }
        return open(ReplyBuilder.reply(
            to: message, body: model.body(of: id), references: controller.references(of: id), all: all, from: account.address,
            ownAddresses: Set(model.accounts.map(\.address)), calendar: model.calendar))
    }

    func startForward() -> Draft.ID? {
        guard let id = selection.first, let message = message(id),
            let account = model.accounts.first(where: { $0.id == message.accountID })
        else { return nil }
        let draftID = open(ReplyBuilder.forward(message, body: model.body(of: id), from: account.address, calendar: model.calendar))
        // Final review I6: its Compose window fetches and attaches the original's files.
        if let draftID { model.forwardedAttachments[draftID] = model.attachments.filter { $0.messageID == id } }
        return draftID
    }

    /// From the selected message's account, else the account on screen, else the first.
    func startNewMessage() -> Draft.ID? {
        guard model.syncController != nil else { return nil }
        let onScreen: Account.ID? = if case .mail(.account(let id)) = model.navigator.screen { id } else { nil }
        let preferred = selection.first.flatMap { message($0)?.accountID } ?? onScreen
        guard let account = model.accounts.first(where: { $0.id == preferred }) ?? model.accounts.first else { return nil }
        return open(ReplyBuilder.new(account: account))
    }

    /// Final review I5: a message in Drafts opens in Compose. Its local draft if there is one
    /// (same Message-ID); otherwise a local draft made from the server copy, which keeps that
    /// Message-ID, so saving it replaces the copy.
    func startEditingDraft(_ message: Message) -> Draft.ID? {
        guard let controller = model.syncController else { return nil }
        if let local = controller.draft(messageIDHeader: message.messageIDHeader, account: message.accountID) { return local.id }
        let body = model.body(of: message.id)
        let text = ComposeModel.editorText(html: body?.sanitizedHTML ?? "", plain: body?.plainText ?? message.snippet)
        let written = HTMLWriter.write(text)
        let draft = Draft(id: UUID(), accountID: message.accountID, messageIDHeader: message.messageIDHeader, to: message.to, cc: message.cc,
                          bcc: [], subject: message.subject, html: written.html, plainText: written.plainText, attachments: [],
                          inReplyTo: nil, references: controller.references(of: message.id), modifiedAt: Date())
        return open(ReplyBuilder.Start(draft: draft, text: text))
    }

    /// Whether the message sits in a Drafts mailbox.
    func isDraft(_ message: Message) -> Bool {
        !model.mailboxIDs(role: .drafts).isDisjoint(with: message.mailboxIDs)
    }

    private func open(_ start: ReplyBuilder.Start) -> Draft.ID? {
        guard let controller = model.syncController else { return nil }
        controller.saveDraft(start.draft)
        model.composeTexts[start.draft.id] = start.text
        return start.draft.id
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
