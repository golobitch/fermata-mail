import FermataCore
import FermataSync
import Foundation

/// One row of the Outbox (Outbox.dc.html): a send, with what its stage says and offers (spec
/// section 14; owner's answers 3 and 4). The stage moves with the clock, so the view asks at
/// the time it draws.
public struct OutboxRow: Identifiable, Equatable {
    /// What a row's pane offers. Each acts on the send it is drawn for (SendActions).
    public enum Action: Hashable, Sendable {
        case undo, edit, sendNow
        /// A failed send's Open Draft and Dismiss, as the failure notice offers them.
        case openDraft, dismiss

        public var title: String {
            switch self {
            case .undo: "Undo"
            case .edit: "Edit"
            case .sendNow: "Send now"
            case .openDraft: "Open Draft"
            case .dismiss: "Dismiss"
            }
        }
    }

    /// The stage chip's colours: plain, a send being tried again (`warningBackground`), or one
    /// that failed (`badBackground`).
    public enum Tone: Equatable, Sendable {
        case plain, warning, failed
    }

    public let send: WaitingSend
    public var id: OutboxAction.ID { send.id }
    /// "To Ana Novak"
    public let to: String
    /// "Work"
    public let accountName: String
    public let accountColorHex: String
    public let subject: String
    /// The draft's first line.
    public let firstLine: String
    /// Its draft is still there, so a failed send can offer Open Draft, as the failure notice
    /// does.
    let hasDraft: Bool

    init(_ send: WaitingSend, model: AppModel) {
        self.send = send
        to = send.firstRecipient.isEmpty ? "(No recipient)" : "To \(send.firstRecipient)"
        let account = model.account(send.accountID)
        accountName = account?.displayName ?? ""
        accountColorHex = account?.colorHex ?? ""
        subject = send.subject
        firstLine = OutboxDraft.firstLine(of: send.draftID, model: model)
        hasDraft = OutboxDraft.exists(send.draftID, model: model)
    }

    /// "Sends in 0:28", "Waiting to send" once its time is up (answer 3), "Sending…", "Couldn’t
    /// send yet. Trying again" once tried (answer 4), or why it failed.
    public func status(at now: Date) -> String {
        switch send.stage(at: now) {
        case .counting(let until): "Sends in \(SendDesk.clock(until.timeIntervalSince(now)))"
        case .due: "Waiting to send"
        case .sending: "Sending…"
        case .stalled: "Couldn’t send yet. Trying again"
        case .failed(let reason): reason
        }
    }

    /// The pane header's narrow form, for when the status and "from Work" don't fit beside the
    /// buttons: the clock alone ("0:28") while it counts, the whole stage text otherwise.
    public func shortStatus(at now: Date) -> String {
        if case .counting(let until) = send.stage(at: now) { return SendDesk.clock(until.timeIntervalSince(now)) }
        return status(at: now)
    }

    /// Undo and Edit until the send begins to go, and Send now while it counts down (answer 3).
    /// Edit only once it has been tried (answer 4). Open Draft and Dismiss once it has failed,
    /// Open Draft only while its draft is there.
    public func actions(at now: Date) -> [Action] {
        switch send.stage(at: now) {
        case .counting: [.undo, .edit, .sendNow]
        case .due: [.undo, .edit]
        case .sending: []
        case .stalled: [.edit]
        case .failed: hasDraft ? [.openDraft, .dismiss] : [.dismiss]
        }
    }

    public func tone(at now: Date) -> Tone {
        switch send.stage(at: now) {
        case .counting, .due, .sending: .plain
        case .stalled: .warning
        case .failed: .failed
        }
    }
}

/// The Outbox's list column (Outbox.dc.html, section): the desk's sends, in its order.
public struct OutboxModel {
    /// Under the rows.
    public static let footer = "Mail waits here, on this Mac, until its delay ends. Until then nothing has gone to the server."

    public let rows: [OutboxRow]
    /// Under the title: "1 waiting · 1 could not be sent yet". Once the last row goes, the
    /// Outbox stays open and reads "Nothing is waiting to be sent." (plan call 10).
    public let line: String

    public init(model: AppModel) {
        rows = model.sendDesk.sends.map { OutboxRow($0, model: model) }
        var waiting = 0, stalled = 0, failed = 0
        for send in model.sendDesk.sends {
            switch send.stage {
            case .counting, .due, .sending: waiting += 1
            case .stalled: stalled += 1
            case .failed: failed += 1
            }
        }
        let parts = [(waiting, "waiting"), (stalled, "could not be sent yet"), (failed, "failed")]
            .filter { count, _ in count > 0 }
            .map { count, what in "\(count) \(what)" }
        line = parts.isEmpty ? "Nothing is waiting to be sent." : parts.joined(separator: " · ")
    }

    /// The row with this ID, while it is listed: the pane shows the selected send, and none once
    /// it has gone.
    public func row(_ id: OutboxAction.ID?) -> OutboxRow? {
        rows.first { $0.id == id }
    }
}

/// The Outbox's pane for the selected send (Outbox.dc.html, main): its title, who it goes to,
/// and its draft's body for the locked-down body view. The header's status and actions are the
/// row's.
public struct OutboxPane {
    public let row: OutboxRow
    /// "from Work", after the status in the header.
    public let from: String
    /// "from Work · not sent yet", under the recipient.
    public let fromLine: String
    /// Sanitised HTML or plain paragraphs, as the reading pane shows a message's body.
    public let body: ReadingPaneModel.Body

    public init(row: OutboxRow, model: AppModel) {
        self.row = row
        from = "from \(row.accountName)"
        fromLine = "from \(row.accountName) · not sent yet"
        body = OutboxDraft.body(of: row.send.draftID, model: model)
    }
}

/// A waiting send's draft: in store mode the store's draft, in fixture mode a fixture message.
enum OutboxDraft {
    /// The draft is there to open: the store has it, or in fixture mode the fixture message.
    static func exists(_ id: Draft.ID, model: AppModel) -> Bool {
        guard let controller = model.syncController else { return model.messages.contains { $0.id == id } }
        return controller.draft(id) != nil
    }

    /// Its first line of text: the store draft's first non-empty line, or the fixture message's
    /// snippet.
    static func firstLine(of id: Draft.ID, model: AppModel) -> String {
        guard let controller = model.syncController else {
            return model.messages.first { $0.id == id }?.snippet ?? ""
        }
        let lines = controller.draft(id)?.plainText.split(whereSeparator: \.isNewline) ?? []
        return lines.lazy.map { $0.trimmingCharacters(in: .whitespaces) }.first { !$0.isEmpty } ?? ""
    }

    /// The store draft's HTML, sanitised as a downloaded body is, or its plain text; in fixture
    /// mode the message's body, as the reading pane reads it.
    static func body(of id: Draft.ID, model: AppModel) -> ReadingPaneModel.Body {
        guard let controller = model.syncController else {
            if let html = model.body(of: id)?.sanitizedHTML { return .html(html) }
            let text = model.body(of: id)?.plainText ?? model.messages.first { $0.id == id }?.snippet ?? ""
            return .paragraphs(ReadingPaneModel.paragraphs(of: text))
        }
        guard let draft = controller.draft(id) else { return .paragraphs([]) }
        if !draft.html.isEmpty { return .html(HTMLSanitizer.sanitize(draft.html)) }
        return .paragraphs(ReadingPaneModel.paragraphs(of: draft.plainText))
    }
}
