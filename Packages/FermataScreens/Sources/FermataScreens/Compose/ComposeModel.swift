import FermataCore
import Foundation
import Observation
import UniformTypeIdentifiers

/// "Work — Google Workspace", for the From picker.
public struct AccountOption: Identifiable, Hashable {
    public let id: Account.ID
    public let label: String
    public let colorHex: String
}

/// One Compose window's draft (Compose.dc.html). In fixture mode it shows phase 0's fixture
/// draft. In store mode (task 2.5b) it edits a real `Draft`: saved locally `saveDelay` after
/// each change, saved to the server's Drafts on close and at most every 30 s (plan call 7),
/// and sent after the send delay.
@Observable public final class ComposeModel {
    public var fromAccountID: Account.ID { didSet { scheduleSave() } }
    public let fromOptions: [AccountOption]
    public var to: [EmailAddress] { didSet { scheduleSave() } }
    public var cc: [EmailAddress] = [] { didSet { scheduleSave() } }
    public var bcc: [EmailAddress] = [] { didSet { scheduleSave() } }
    public var subject: String { didSet { scheduleSave() } }
    /// Addresses typed but not yet confirmed with Return or a comma (final review I8).
    public var pendingTo = ""
    public var pendingCc = ""
    public var pendingBcc = ""
    /// Why Send refused, or a forwarded file couldn't be fetched, shown in the window.
    public var sendProblem: String?
    /// A forward's original attachments, still to fetch and attach (final review I6).
    private var forwarded: [Attachment] = []
    public let paragraphsBefore: [String]
    public let paragraphsAfter: [String]
    public let freeTimes: FreeTimesModel

    /// Store mode: the draft being edited, and the text the editor opens with.
    public private(set) var draftID: Draft.ID?
    private(set) var messageIDHeader: String?
    public let initialText: NSAttributedString?
    private var inReplyTo: String?
    private var references: [String] = []
    public private(set) var attachments: [DraftAttachment] = [] { didSet { scheduleSave() } }
    private var latestText: NSAttributedString?
    /// Writes the editor's text as HTML and its plain-text twin; `nil` for the fixture draft.
    public typealias TextWriter = @MainActor (NSAttributedString) -> (html: String, plainText: String)
    private let writeText: TextWriter?
    private var finished = false
    private var lastServerSave: Date?
    @ObservationIgnored private var saveTask: Task<Void, Never>?
    @ObservationIgnored private weak var model: AppModel?
    private let saveDelay: Duration
    static let serverSaveInterval: TimeInterval = 30

    private let accountNames: [Account.ID: String]

    /// Phase 0: the fixture draft, with its free-times block.
    public init(draftID: Message.ID, model: AppModel) {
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
        writeText = nil
        saveDelay = .seconds(2)
        self.model = model  // the footer reads the send delay
    }

    /// Task 2.5b: a real draft, the text the editor opens with, and how that text is written as
    /// HTML (the Mac app's `HTMLWriter`). The free-times block waits for phase 5.
    public init(draft: Draft, text: NSAttributedString, forwarded: [Attachment] = [], writer: @escaping TextWriter,
         model: AppModel, saveDelay: Duration = .seconds(2)) {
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
        initialText = text
        self.forwarded = forwarded
        writeText = writer
        self.model = model
        self.saveDelay = saveDelay
    }

    public var isStoreDraft: Bool { draftID != nil }

    /// "Draft saved to Work · undo send 10 s", with the delay from the preferences.
    public var footerNote: String {
        let delay = model?.preferences.sendDelay ?? .tenSeconds
        return "Draft saved to \(accountNames[fromAccountID] ?? "") · \(delay.footerNote)"
    }

    // MARK: Editing (task 2.5b)

    public func textChanged(_ text: NSAttributedString) {
        latestText = NSAttributedString(attributedString: text)
        scheduleSave()
    }

    /// Saves locally now; on close the server's Drafts gets it too.
    public func close() {
        guard isStoreDraft, !finished else { return }
        saveTask?.cancel()
        saveNow()
        queueServerSave()
        finished = true
    }

    /// Adds what was typed but not confirmed, then refuses a message with no recipient. These
    /// checks run at every Send, an edited message's too (spec section 14). `false` when it
    /// wasn't sent, so the window stays open.
    @discardableResult
    public func send() -> Bool {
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
        // The delay set now; a message already waiting keeps its own (spec section 14). The store
        // refuses a second send of a draft that has one waiting: the window stays open and says so.
        guard controller.send(draftID: draftID, account: fromAccountID, delay: model.preferences.sendDelay.rawValue) != nil else {
            sendProblem = "Couldn't send this message. It may already be waiting in the Outbox."
            return false
        }
        finished = true
        return true
    }

    private static func addresses(in typed: String, besides existing: [EmailAddress]) -> [EmailAddress] {
        var taken = Set(existing.map { $0.address.lowercased() })
        return typed.split(separator: ",").compactMap { RecipientParser.parse(String($0)) }.filter { taken.insert($0.address.lowercased()).inserted }
    }

    public func discard() {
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
    public func attach(_ source: URL) throws {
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
    public func attachForwardedFiles() async {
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

    public func removeAttachment(_ id: DraftAttachment.ID) {
        guard let index = attachments.firstIndex(where: { $0.id == id }) else { return }
        try? FileManager.default.removeItem(atPath: attachments[index].localPath)
        attachments.remove(at: index)
    }

    /// The warning under the attachments when the message outgrows the server's limit.
    public var sizeWarning: String? {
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
        guard let draftID, let messageIDHeader, let writeText else { return nil }
        let written = writeText(latestText ?? initialText ?? NSAttributedString())
        return Draft(id: draftID, accountID: fromAccountID, messageIDHeader: messageIDHeader, to: to, cc: cc, bcc: bcc,
                     subject: subject, html: written.html, plainText: written.plainText, attachments: attachments,
                     inReplyTo: inReplyTo, references: references, modifiedAt: Date())
    }
}
