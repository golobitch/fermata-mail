import AppKit
import FermataCore
import FermataScreens

// The AppKit half of Compose: a draft starts, or reopens, with the editor's text in AppKit's
// fonts (ReplyBuilder, ComposeEditor), and that text is written as HTML by HTMLWriter. The rest
// of MailActions and ComposeModel is in FermataScreens.

extension MailActions {
    // MARK: Compose (task 2.5b)

    /// A reply to the selected message, saved as a draft; its ID, for the Compose window.
    /// Nothing with several selected (List only): Reply answers one message.
    func startReply(all: Bool) -> Draft.ID? {
        guard let controller = model.syncController, let id = single, let message = message(id),
            let account = model.accounts.first(where: { $0.id == message.accountID })
        else { return nil }
        return open(ReplyBuilder.reply(
            to: message, body: model.body(of: id), references: controller.references(of: id), all: all, from: account.address,
            ownAddresses: Set(model.accounts.map(\.address)), calendar: model.calendar))
    }

    /// The selected message, forwarded; like Reply, it needs a single message selected.
    func startForward() -> Draft.ID? {
        guard let id = single, let message = message(id),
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
    /// Message-ID, so saving it replaces the copy. A local draft a send still waits to read opens
    /// through the send desk's Edit, or not at all (R23).
    func startEditingDraft(_ message: Message) -> Draft.ID? {
        guard let controller = model.syncController else { return nil }
        if let local = controller.draft(messageIDHeader: message.messageIDHeader, account: message.accountID) {
            return SendActions(model: model).draftToOpen(local.id)
        }
        let body = model.body(of: message.id)
        let text = ComposeModel.editorText(html: body?.sanitizedHTML ?? "", plain: body?.plainText ?? message.snippet)
        let written = HTMLWriter.write(text)
        let draft = Draft(id: UUID(), accountID: message.accountID, messageIDHeader: message.messageIDHeader, to: message.to, cc: message.cc,
                          bcc: [], subject: message.subject, html: written.html, plainText: written.plainText, attachments: [],
                          inReplyTo: nil, references: controller.references(of: message.id), modifiedAt: Date())
        return open(ReplyBuilder.Start(draft: draft, text: text))
    }

    private func open(_ start: ReplyBuilder.Start) -> Draft.ID? {
        guard let controller = model.syncController else { return nil }
        controller.saveDraft(start.draft)
        model.composeTexts[start.draft.id] = start.text
        return start.draft.id
    }
}

extension ComposeModel {
    /// Task 2.5b: a real draft, its text written by `HTMLWriter`.
    convenience init(start: ReplyBuilder.Start, forwarded: [Attachment] = [], model: AppModel, saveDelay: Duration = .seconds(2)) {
        self.init(draft: start.draft, text: start.text, forwarded: forwarded, writer: HTMLWriter.write, model: model, saveDelay: saveDelay)
    }

    /// The window's draft: from the store when there is one. In store mode a window whose draft
    /// is gone (restored after a send, say) starts a new one; only fixture mode shows the
    /// fixture draft.
    static func open(draftID: UUID?, model: AppModel) -> ComposeModel {
        if let controller = model.syncController {
            if let draftID, let draft = controller.draft(draftID) {
                let text = model.composeTexts.removeValue(forKey: draftID) ?? editorText(html: draft.html, plain: draft.plainText)
                return ComposeModel(start: ReplyBuilder.Start(draft: draft, text: text),
                                    forwarded: model.forwardedAttachments.removeValue(forKey: draftID) ?? [], model: model)
            }
            if let newID = MailActions(model: model).startNewMessage(), let draft = controller.draft(newID) {
                let text = model.composeTexts.removeValue(forKey: newID) ?? NSAttributedString()
                return ComposeModel(start: ReplyBuilder.Start(draft: draft, text: text), model: model)
            }
        }
        return ComposeModel(draftID: model.screens.composeDraftID, model: model)
    }

    /// A saved draft reopened (after Undo, say): its HTML in the editor's own fonts, keeping
    /// bold, italic, underline and links. Quote marks don't survive the round trip.
    static func editorText(html: String, plain: String) -> NSAttributedString {
        guard !html.isEmpty, let data = html.data(using: .utf8),
            let imported = try? NSMutableAttributedString(
                data: data, options: [.documentType: NSAttributedString.DocumentType.html, .characterEncoding: String.Encoding.utf8.rawValue],
                documentAttributes: nil)
        else { return NSAttributedString(string: plain, attributes: ComposeEditor.bodyAttributes) }
        let whole = NSRange(location: 0, length: imported.length)
        let base = ComposeEditor.bodyAttributes
        var fonts: [(NSRange, NSFont)] = []
        imported.enumerateAttribute(.font, in: whole) { value, range, _ in
            let traits = (value as? NSFont).map { NSFontManager.shared.traits(of: $0) } ?? []
            var font = base[.font] as? NSFont ?? NSFont.systemFont(ofSize: 14)
            if traits.contains(.boldFontMask) { font = NSFontManager.shared.convert(font, toHaveTrait: .boldFontMask) }
            if traits.contains(.italicFontMask) { font = NSFontManager.shared.convert(font, toHaveTrait: .italicFontMask) }
            fonts.append((range, font))
        }
        for key in [NSAttributedString.Key.foregroundColor, .backgroundColor, .paragraphStyle] { imported.removeAttribute(key, range: whole) }
        imported.addAttributes(base.filter { $0.key != .font }, range: whole)
        for (range, font) in fonts { imported.addAttribute(.font, value: font, range: range) }
        return imported
    }
}
