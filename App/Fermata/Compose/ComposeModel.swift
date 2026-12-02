import AppKit
import FermataCore
import Foundation
import Observation
import UniformTypeIdentifiers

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
    /// Addresses typed but not yet confirmed with Return or a comma (final review I8).
    var pendingTo = ""
    var pendingCc = ""
    var pendingBcc = ""
    /// Why Send refused, or a forwarded file couldn't be fetched, shown in the window.
    var sendProblem: String?
    /// A forward's original attachments, still to fetch and attach (final review I6).
    private var forwarded: [Attachment] = []
    let paragraphsBefore: [String]
    let paragraphsAfter: [String]
    let freeTimes: FreeTimesModel

    /// Store mode: the draft being edited, and the text the editor opens with.
    private(set) var draftID: Draft.ID?
    private(set) var messageIDHeader: String?
    let initialText: NSAttributedString?
    private var inReplyTo: String?
    private var references: [String] = []
    private(set) var attachments: [DraftAttachment] = [] { didSet { scheduleSave() } }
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
                let compose = ComposeModel(start: ReplyBuilder.Start(draft: draft, text: text), model: model)
                compose.forwarded = model.forwardedAttachments.removeValue(forKey: draftID) ?? []
                return compose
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

    /// Adds what was typed but not confirmed, then refuses a message with no recipient.
    /// `false` when it wasn't sent, so the window stays open.
    @discardableResult
    func send() -> Bool {
        guard let draftID, !finished, let model, let controller = model.syncController else { return false }
        to += Self.addresses(in: pendingTo, besides: to)
        cc += Self.addresses(in: pendingCc, besides: cc)
        bcc += Self.addresses(in: pendingBcc, besides: bcc)
        pendingTo = ""
        pendingCc = ""
        pendingBcc = ""
        guard !(to.isEmpty && cc.isEmpty && bcc.isEmpty) else {
            sendProblem = "Add at least one recipient."
            return false
        }
        sendProblem = nil
        saveTask?.cancel()
        saveNow()
        finished = true
        if let action = controller.send(draftID: draftID, account: fromAccountID) {
            model.pendingSend = AppModel.PendingSend(actionID: action, draftID: draftID,
                                                     until: Date().addingTimeInterval(Policy.undoSendWindow / .seconds(1)))
        }
        return true
    }

    private static func addresses(in typed: String, besides existing: [EmailAddress]) -> [EmailAddress] {
        var taken = Set(existing.map { $0.address.lowercased() })
        return typed.split(separator: ",").compactMap { RecipientParser.parse(String($0)) }.filter { taken.insert($0.address.lowercased()).inserted }
    }

    func discard() {
        guard let draftID, let messageIDHeader, !finished, let controller = model?.syncController else { return }
        saveTask?.cancel()
        finished = true
        controller.discardDraft(draftID, messageIDHeader: messageIDHeader, account: fromAccountID)
        if let folder = filesFolder { try? FileManager.default.removeItem(at: folder) }
    }

    // MARK: Attachments (task 2.5c)

    /// This draft's own folder for copied files.
    private var filesFolder: URL? {
        guard let draftID, let model else { return nil }
        return model.draftFilesFolder.appending(path: draftID.uuidString, directoryHint: .isDirectory)
    }

    /// Copies the file into the draft's folder, so the draft keeps it whatever happens to the original.
    func attach(_ source: URL) throws {
        guard let folder = filesFolder else { return }
        let files = FileManager.default
        try files.createDirectory(at: folder, withIntermediateDirectories: true)
        let name = source.lastPathComponent
        var target = folder.appending(path: name)
        var copy = 2
        while files.fileExists(atPath: target.path) {
            let stem = (name as NSString).deletingPathExtension
            let ext = (name as NSString).pathExtension
            target = folder.appending(path: ext.isEmpty ? "\(stem) \(copy)" : "\(stem) \(copy).\(ext)")
            copy += 1
        }
        let accessing = source.startAccessingSecurityScopedResource()
        defer { if accessing { source.stopAccessingSecurityScopedResource() } }
        try files.copyItem(at: source, to: target)
        let size = (try? files.attributesOfItem(atPath: target.path)[.size] as? Int) ?? 0
        let type = UTType(filenameExtension: target.pathExtension)?.preferredMIMEType ?? "application/octet-stream"
        attachments.append(DraftAttachment(id: UUID(), filename: target.lastPathComponent, mimeType: type, byteCount: size, localPath: target.path))
    }

    /// Fetches a forward's original files (or takes them from disk) and attaches a copy of each.
    func attachForwardedFiles() async {
        let pending = forwarded
        forwarded = []
        guard let controller = model?.syncController else { return }
        for attachment in pending {
            do {
                try attach(try await controller.download(attachment))
            } catch {
                sendProblem = "Couldn't fetch “\(attachment.filename)” to forward it."
            }
        }
    }

    func removeAttachment(_ id: DraftAttachment.ID) {
        guard let index = attachments.firstIndex(where: { $0.id == id }) else { return }
        try? FileManager.default.removeItem(atPath: attachments[index].localPath)
        attachments.remove(at: index)
    }

    /// The warning under the attachments when the message outgrows the server's limit.
    var sizeWarning: String? {
        guard let account = model?.accounts.first(where: { $0.id == fromAccountID }), account.provider == .iCloud else { return nil }
        return Self.sizeWarning(total: attachments.reduce(0) { $0 + $1.byteCount }, limit: Self.iCloudSizeLimit, service: account.serviceName)
    }

    /// iCloud's SMTP limit, from its EHLO SIZE (checked 2026-12-01); the sync layer reads the live value.
    static let iCloudSizeLimit = 28_319_744

    static func sizeWarning(total: Int, limit: Int, service: String) -> String? {
        total > limit ? "This message is larger than \(service) accepts (\(limit / 1_048_576) MB)." : nil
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
