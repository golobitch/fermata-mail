import AppKit
import FermataCore
import Foundation
import Observation

/// "Work — Google Workspace", for the From picker.
struct AccountOption: Identifiable, Hashable {
    let id: Account.ID
    let label: String
    let colorHex: String
}

/// One Compose window's draft (Compose.dc.html). In fixture mode it shows phase 0's fixture
/// draft. In store mode (task 2.5b) it edits a real `Draft`: saved locally `saveDelay` after
/// each change, saved to the server's Drafts on close and at most every 30 s (plan call 7),
/// and sent after the undo window.
@Observable final class ComposeModel {
    var fromAccountID: Account.ID { didSet { scheduleSave() } }
    let fromOptions: [AccountOption]
    var to: [EmailAddress] { didSet { scheduleSave() } }
    var cc: [EmailAddress] = [] { didSet { scheduleSave() } }
    var bcc: [EmailAddress] = [] { didSet { scheduleSave() } }
    var subject: String { didSet { scheduleSave() } }
    let paragraphsBefore: [String]
    let paragraphsAfter: [String]
    let freeTimes: FreeTimesModel

    /// Store mode: the draft being edited, and the text the editor opens with.
    private(set) var draftID: Draft.ID?
    private(set) var messageIDHeader: String?
    let initialText: NSAttributedString?
    private var inReplyTo: String?
    private var references: [String] = []
    private var attachments: [DraftAttachment] = []
    private var latestText: NSAttributedString?
    private var finished = false
    private var lastServerSave: Date?
    @ObservationIgnored private var saveTask: Task<Void, Never>?
    @ObservationIgnored private weak var model: AppModel?
    private let saveDelay: Duration
    static let serverSaveInterval: TimeInterval = 30

    private let accountNames: [Account.ID: String]

    /// Phase 0: the fixture draft, with its free-times block.
    init(draftID: Message.ID, model: AppModel) {
        let draft = model.messages.first { $0.id == draftID }
        fromAccountID = draft?.accountID ?? model.accounts.first?.id ?? UUID()
        fromOptions = model.accounts.map {
            AccountOption(id: $0.id, label: "\($0.displayName) — \($0.serviceName)", colorHex: $0.colorHex)
        }
        accountNames = Dictionary(uniqueKeysWithValues: model.accounts.map { ($0.id, $0.displayName) })
        to = draft?.to ?? []
        subject = draft?.subject ?? ""

        let text = model.body(of: draftID)?.plainText ?? ""
        let paragraphs = ReadingPaneModel.paragraphs(of: text)
        let split = min(model.screens.composeFreeTimesAfterParagraph, paragraphs.count)
        paragraphsBefore = Array(paragraphs.prefix(split))
        paragraphsAfter = Array(paragraphs.dropFirst(split))

        let checked = model.calendars.filter { $0.isVisible && !$0.isReadOnly }.count
        freeTimes = FreeTimesModel(
            slots: model.screens.offeredSlots, preselected: model.screens.offeredSlotsPreselected,
            checkedCalendarCount: checked, calendar: model.calendar)
        initialText = nil
        saveDelay = .seconds(2)
    }

    /// Task 2.5b: a real draft. The free-times block waits for phase 5.
    init(start: ReplyBuilder.Start, model: AppModel, saveDelay: Duration = .seconds(2)) {
        let draft = start.draft
        fromAccountID = draft.accountID
        fromOptions = model.accounts.map {
            AccountOption(id: $0.id, label: "\($0.displayName) — \($0.address)", colorHex: $0.colorHex)
        }
        accountNames = Dictionary(uniqueKeysWithValues: model.accounts.map { ($0.id, $0.displayName) })
        to = draft.to
        cc = draft.cc
        bcc = draft.bcc
        subject = draft.subject
        paragraphsBefore = []
        paragraphsAfter = []
        freeTimes = FreeTimesModel(slots: [], preselected: [], checkedCalendarCount: 0, calendar: model.calendar)
        draftID = draft.id
        messageIDHeader = draft.messageIDHeader
        inReplyTo = draft.inReplyTo
        references = draft.references
        attachments = draft.attachments
        initialText = start.text
        self.model = model
        self.saveDelay = saveDelay
    }

    /// The window's draft: from the store when there is one. In store mode a window whose draft
    /// is gone (restored after a send, say) starts a new one; only fixture mode shows the
    /// fixture draft.
    static func open(draftID: UUID?, model: AppModel) -> ComposeModel {
        if let controller = model.syncController {
            if let draftID, let draft = controller.draft(draftID) {
                let text = model.composeTexts.removeValue(forKey: draftID) ?? editorText(html: draft.html, plain: draft.plainText)
                return ComposeModel(start: ReplyBuilder.Start(draft: draft, text: text), model: model)
            }
            if let newID = MailActions(model: model).startNewMessage(), let draft = controller.draft(newID) {
                let text = model.composeTexts.removeValue(forKey: newID) ?? NSAttributedString()
                return ComposeModel(start: ReplyBuilder.Start(draft: draft, text: text), model: model)
            }
        }
        return ComposeModel(draftID: model.screens.composeDraftID, model: model)
    }

    var isStoreDraft: Bool { draftID != nil }

    /// "Draft saved to Work · undo send 10 s", with the window from `Policy`.
    var footerNote: String {
        "Draft saved to \(accountNames[fromAccountID] ?? "") · undo send \(Policy.undoSendWindow.components.seconds) s"
    }

    // MARK: Editing (task 2.5b)

    func textChanged(_ text: NSAttributedString) {
        latestText = NSAttributedString(attributedString: text)
        scheduleSave()
    }

    /// Saves locally now; on close the server's Drafts gets it too.
    func close() {
        guard isStoreDraft, !finished else { return }
        saveTask?.cancel()
        saveNow()
        queueServerSave()
        finished = true
    }

    func send() {
        guard let draftID, !finished, let model, let controller = model.syncController else { return }
        saveTask?.cancel()
        saveNow()
        finished = true
        if let action = controller.send(draftID: draftID, account: fromAccountID) {
            model.pendingSend = AppModel.PendingSend(actionID: action, draftID: draftID,
                                                     until: Date().addingTimeInterval(Policy.undoSendWindow / .seconds(1)))
        }
    }

    func discard() {
        guard let draftID, let messageIDHeader, !finished, let controller = model?.syncController else { return }
        saveTask?.cancel()
        finished = true
        controller.discardDraft(draftID, messageIDHeader: messageIDHeader, account: fromAccountID)
    }

    private func scheduleSave() {
        guard isStoreDraft, !finished else { return }
        saveTask?.cancel()
        let delay = saveDelay
        saveTask = Task { [weak self] in
            guard (try? await Task.sleep(for: delay)) != nil, let self else { return }
            saveNow()
            if lastServerSave.map({ Date().timeIntervalSince($0) >= Self.serverSaveInterval }) ?? true { queueServerSave() }
        }
    }

    private func saveNow() {
        guard let draft = currentDraft() else { return }
        model?.syncController?.saveDraft(draft)
    }

    private func queueServerSave() {
        guard let draftID else { return }
        model?.syncController?.queueDraftSave(draftID, account: fromAccountID)
        lastServerSave = Date()
    }

    private func currentDraft() -> Draft? {
        guard let draftID, let messageIDHeader else { return nil }
        let written = HTMLWriter.write(latestText ?? initialText ?? NSAttributedString())
        return Draft(id: draftID, accountID: fromAccountID, messageIDHeader: messageIDHeader, to: to, cc: cc, bcc: bcc,
                     subject: subject, html: written.html, plainText: written.plainText, attachments: attachments,
                     inReplyTo: inReplyTo, references: references, modifiedAt: Date())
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
