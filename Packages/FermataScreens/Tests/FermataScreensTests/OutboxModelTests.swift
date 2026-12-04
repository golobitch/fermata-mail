import FermataCore
import FermataSync
import Foundation
import Testing
@testable import FermataScreens

/// Send delay, task 9: the Outbox lists every waiting send, with what its stage says and offers
/// (Outbox.dc.html; spec section 14; owner's answers 3 and 4). Fixture mode reads the fixture
/// instant, so the clock reads 0:28.
struct OutboxModelTests {
    static let t0 = SendDeskTests.t0

    /// Outbox.dc.html: Ana Novak's reply counts down from 0:28; Eva Petek's has been tried once.
    static func outboxModel() throws -> AppModel {
        let model = try fixtureModel()
        _ = model.applyLaunch(screen: "outbox")
        return model
    }

    static func send(_ stage: WaitingSend.Stage, tried: Bool = false) -> WaitingSend {
        SendDeskTests.send(stage, tried: tried)
    }

    /// A failed send of `draft`, which in fixture mode is a fixture message.
    static func failed(draft: Draft.ID) -> WaitingSend {
        WaitingSend(id: UUID(), draftID: draft, accountID: FixtureIDs.work, subject: "Re: Q1 roadmap review", firstRecipient: "Ana Novak",
                    stage: .failed(reason: "Refused."), tried: true)
    }

    /// The row the Outbox lists for `send`, on a fixture model that lists only it.
    static func row(_ send: WaitingSend) throws -> OutboxRow {
        let model = try fixtureModel()
        model.sendDesk.show([send])
        return try #require(OutboxModel(model: model).rows.first)
    }

    // MARK: The sidebar

    /// Spec section 14: a favourite under Drafts, shown only while it holds something. Its count
    /// is the number of rows, as in the mock.
    @Test func favouriteCountsTheRows() throws {
        #expect(SidebarCounts(model: try fixtureModel()).outbox == 0, "nothing waits: no favourite")
        let sending = try fixtureModel()
        _ = sending.applyLaunch(screen: "sending")
        #expect(SidebarCounts(model: sending).outbox == 1, "MainSending.dc.html")

        let model = try Self.outboxModel()
        #expect(SidebarCounts(model: model).outbox == 2, "Outbox.dc.html")
        model.sendDesk.show(model.sendDesk.sends + [Self.send(.sending), Self.send(.failed(reason: "Refused."), tried: true)])
        #expect(SidebarCounts(model: model).outbox == 4, "every row, failed ones too")
        model.sendDesk.show([])
        #expect(SidebarCounts(model: model).outbox == 0)
    }

    // MARK: The rows

    /// Each stage's chip (owner's answers 3 and 4); a failed send says why.
    @Test func stageText() throws {
        let counting = try Self.row(SendDeskTests.counting(28))
        #expect(counting.status(at: Self.t0) == "Sends in 0:28")
        #expect(counting.status(at: Self.t0.addingTimeInterval(27.5)) == "Sends in 0:01")
        #expect(counting.status(at: Self.t0.addingTimeInterval(28)) == "Waiting to send", "its time is up")
        #expect(try Self.row(Self.send(.due)).status(at: Self.t0) == "Waiting to send", "with the delay Off too")
        #expect(try Self.row(Self.send(.sending)).status(at: Self.t0) == "Sending…")
        #expect(try Self.row(Self.send(.stalled, tried: true)).status(at: Self.t0) == "Couldn’t send yet. Trying again")
        #expect(try Self.row(Self.send(.failed(reason: "The server refused the change."), tried: true)).status(at: Self.t0)
                    == "The server refused the change.")

        // The pane header's narrow form (Outbox.dc.html at the minimum window): the clock alone
        // while it counts, the whole stage text otherwise.
        #expect(counting.shortStatus(at: Self.t0) == "0:28")
        #expect(counting.shortStatus(at: Self.t0.addingTimeInterval(28)) == "Waiting to send")
        #expect(try Self.row(Self.send(.sending)).shortStatus(at: Self.t0) == "Sending…")
        #expect(try Self.row(Self.send(.stalled, tried: true)).shortStatus(at: Self.t0) == "Couldn’t send yet. Trying again")

        #expect(try Self.row(Self.send(.stalled, tried: true)).tone(at: Self.t0) == .warning, "warningBackground")
        #expect(counting.tone(at: Self.t0) == .plain)
        #expect(try Self.row(Self.send(.failed(reason: "Refused."), tried: true)).tone(at: Self.t0) == .failed)
    }

    /// What each stage offers: Undo and Edit until the send begins, Send now while it counts
    /// (answer 3), Edit only once tried (answer 4), and the notice's Open Draft and Dismiss once
    /// it has failed.
    @Test func actionsForEachStage() throws {
        let counting = try Self.row(SendDeskTests.counting(28))
        #expect(counting.actions(at: Self.t0) == [.undo, .edit, .sendNow])
        #expect(counting.actions(at: Self.t0.addingTimeInterval(28)) == [.undo, .edit], "due: no Send now")
        #expect(try Self.row(Self.send(.due)).actions(at: Self.t0) == [.undo, .edit])
        #expect(try Self.row(Self.send(.stalled, tried: true)).actions(at: Self.t0) == [.edit])
        #expect(try Self.row(Self.send(.sending)).actions(at: Self.t0).isEmpty)
        #expect(try Self.row(Self.failed(draft: FixtureIDs.lukaMessage)).actions(at: Self.t0) == [.openDraft, .dismiss])

        let titles: [OutboxRow.Action: String] = [.undo: "Undo", .edit: "Edit", .sendNow: "Send now", .openDraft: "Open Draft",
                                                  .dismiss: "Dismiss"]
        for (action, title) in titles { #expect(action.title == title) }
    }

    /// A failed send offers Open Draft only while its draft is there, as the failure notice
    /// does; without it, Dismiss alone, and Open Draft opens nothing. Fixture mode reads the
    /// draft from the fixture messages.
    @Test func failedRowOffersOpenDraftOnlyWithItsDraft() throws {
        let model = try fixtureModel()
        let kept = Self.failed(draft: FixtureIDs.lukaMessage), lost = Self.failed(draft: UUID())
        model.sendDesk.show([kept, lost])

        let rows = OutboxModel(model: model).rows
        #expect(rows.map { $0.actions(at: Self.t0) } == [[.openDraft, .dismiss], [.dismiss]])
        let actions = SendActions(model: model)
        #expect(actions.perform(.openDraft, on: lost.id) == nil, "no draft to open")
        #expect(actions.perform(.openDraft, on: kept.id) == FixtureIDs.lukaMessage)
    }

    /// Outbox.dc.html's rows and header line, at the fixture instant.
    @Test func outboxLaunchShowsTheMock() throws {
        let model = try Self.outboxModel()
        let outbox = OutboxModel(model: model)

        #expect(model.navigator.screen == .mail(.outbox))
        #expect(outbox.line == "1 waiting · 1 could not be sent yet")
        #expect(outbox.rows.map(\.to) == ["To Ana Novak", "To Eva Petek"])
        #expect(outbox.rows.map(\.accountName) == ["Work", "Side project"])
        #expect(outbox.rows.map(\.accountColorHex) == ["#3B6FE0", "#5B2A86"])
        #expect(outbox.rows.map(\.subject) == ["Re: Q1 roadmap review", "Re: Invoice 2026-118"])
        #expect(outbox.rows.map(\.firstLine) == ["Thursday at 14:00 clashes with my 1:1 with Luka. Any of these would work…",
                                                 "Paid today. Thanks for sending it early."])
        #expect(outbox.rows.map { $0.status(at: model.now) } == ["Sends in 0:28", "Couldn’t send yet. Trying again"])
        #expect(OutboxModel.footer
                    == "Mail waits here, on this Mac, until its delay ends. Until then nothing has gone to the server.")

        let selected = try #require(outbox.row(model.navigator.selectedSendID), "the mock selects the first row")
        #expect(selected.id == outbox.rows.first?.id)
        let pane = OutboxPane(row: selected, model: model)
        #expect(pane.from == "from Work")
        #expect(pane.fromLine == "from Work · not sent yet")
        // The slots Compose wrote into the reply, as the sanitiser keeps them.
        #expect(pane.body == .html("<p>Hi Ana,</p><p>Thursday at 14:00 clashes with my 1:1 with Luka. Any of these would work for both of us:</p>"
                                   + "<ul><li>Thu 3 Dec 15:00 – 16:00</li><li>Fri 4 Dec 10:00 – 11:00</li><li>Mon 7 Dec 14:00 – 15:00</li></ul>"
                                   + "<p>I’ll bring my top three and rough sizes either way.</p><p>Thanks</p>"))
    }

    /// The header line counts what is waiting, what is being tried again and what failed.
    @Test func headerLine() throws {
        func line(_ sends: [WaitingSend]) throws -> String {
            let model = try fixtureModel()
            model.sendDesk.show(sends)
            return OutboxModel(model: model).line
        }
        #expect(try line([SendDeskTests.counting(28), Self.send(.stalled, tried: true)]) == "1 waiting · 1 could not be sent yet")
        #expect(try line([Self.send(.stalled, tried: true)]) == "1 could not be sent yet", "the mock, after Undo")
        #expect(try line([SendDeskTests.counting(28), Self.send(.due), Self.send(.sending)]) == "3 waiting")
        #expect(try line([Self.send(.failed(reason: "Refused."), tried: true), Self.send(.stalled, tried: true),
                          Self.send(.stalled, tried: true), Self.send(.due)]) == "1 waiting · 2 could not be sent yet · 1 failed")
    }

    /// Plan call 10: when the last row goes, the Outbox stays open, and the favourite goes.
    @Test func emptyOutboxStaysOpen() throws {
        let model = try Self.outboxModel()
        let rows = OutboxModel(model: model).rows
        let actions = SendActions(model: model)

        _ = actions.perform(.undo, on: rows[0].id)
        #expect(OutboxModel(model: model).line == "1 could not be sent yet")
        #expect(actions.perform(.edit, on: rows[1].id) == rows[1].send.draftID)

        let empty = OutboxModel(model: model)
        #expect(empty.rows.isEmpty)
        #expect(empty.line == "Nothing is waiting to be sent.")
        #expect(model.navigator.screen == .mail(.outbox), "it stays open")
        #expect(SidebarCounts(model: model).outbox == 0)
    }

    // MARK: The pane

    /// The pane's Undo, and ⌘Z on it, act on the selected row's send: not the first to go.
    @Test func paneUndoActsOnTheSelectedSend() throws {
        let model = try Self.outboxModel()
        let later = SendActionsTests.addSend(to: model, dueIn: 55)
        let first = try #require(OutboxModel(model: model).rows.first)
        #expect(first.id != later.id, "the first to go is listed first")
        model.navigator.selectedSendID = later.id

        let selected = try #require(OutboxModel(model: model).row(model.navigator.selectedSendID))
        #expect(selected.id == later.id)
        #expect(selected.actions(at: model.now) == [.undo, .edit, .sendNow])
        #expect(model.sendDesk.undoSendTarget(outboxOpen: true, selectedInOutbox: model.navigator.selectedSendID, at: model.now)
                    == later.id, "⌘Z's target")

        _ = SendActions(model: model).perform(.undo, on: selected.id)

        #expect(!model.outbox.contains { $0.id == later.id }, "the selected send was taken back")
        #expect(model.outbox.contains { $0.id == first.id }, "the first to go waits on")
        #expect(model.sendDesk.line(at: model.now) == "Back in Drafts. Nothing was sent.")
        #expect(OutboxModel(model: model).row(model.navigator.selectedSendID) == nil, "nothing is selected in its place")
    }

    /// Send now from the pane ends the wait of the send it shows.
    @Test func paneSendNow() throws {
        let model = try Self.outboxModel()
        let first = try #require(OutboxModel(model: model).rows.first)

        #expect(SendActions(model: model).perform(.sendNow, on: first.id) == nil, "no window")

        #expect(!model.outbox.contains { $0.id == first.id })
        #expect(model.sendDesk.line(at: model.now) == "Sent to Ana Novak.")
    }

    /// R15: "N more waiting" on the banner opens the Outbox at its first row, and the banner
    /// hides, since the Outbox shows the same controls. ⌘Z then belongs to the pane's Undo.
    @Test func moreWaitingOpensTheOutbox() throws {
        let model = try SendActionsTests.sendingModel()
        let next = SendActionsTests.addSend(to: model, dueIn: 55)
        let banner = try #require(model.sendDesk.banner(at: model.now, outboxOpen: model.navigator.isOutboxOpen))
        #expect(banner.moreWaiting == "1 more waiting")
        model.navigator.selectedSendID = next.id

        SendActions(model: model).openOutbox()

        #expect(model.navigator.screen == .mail(.outbox))
        #expect(model.navigator.isOutboxOpen)
        #expect(model.navigator.selectedSendID == banner.sendID, "the first row")
        #expect(model.sendDesk.foot(at: model.now, outboxOpen: model.navigator.isOutboxOpen).banner == nil, "the banner hides")
        #expect(model.sendDesk.undoSendTarget(outboxOpen: true, selectedInOutbox: model.navigator.selectedSendID, at: model.now)
                    == banner.sendID)

        _ = model.navigator.follow(.mailbox(.allInboxes))
        #expect(!model.navigator.isOutboxOpen)
        #expect(model.sendDesk.foot(at: model.now, outboxOpen: model.navigator.isOutboxOpen).banner != nil, "back with the banner")
    }

    // MARK: With the store

    /// A failed row's Open Draft opens its draft and keeps the row (R16); its Dismiss clears that
    /// row's failure, as the notice's Dismiss does, and no other.
    @Test func failedRowOpenDraftAndDismiss() throws {
        let setup = try SendDeskTests.StoreDesk()
        #expect(try setup.compose(subject: "First").send())
        #expect(try setup.compose(subject: "Second").send())
        let sends = try setup.sends()
        #expect(sends.count == 2)
        for send in sends { try setup.store.markFailed(send.id, reason: "The server refused the change.") }
        try setup.show(at: Self.t0)
        let rows = OutboxModel(model: setup.model).rows
        let second = try #require(rows.first { $0.subject == "Second" })
        #expect(second.actions(at: Self.t0) == [.openDraft, .dismiss])
        let actions = SendActions(model: setup.model)

        #expect(actions.perform(.openDraft, on: second.id) == second.send.draftID)
        #expect(try setup.store.snapshot().failedActions.count == 2, "Open Draft keeps the row for Dismiss")

        #expect(actions.perform(.dismiss, on: second.id) == nil)

        let failed = try setup.store.snapshot().failedActions
        #expect(failed.map(\.id) == sends.filter { $0.id != second.id }.map(\.id), "only that row's failure")
    }

    /// A failed send whose draft has gone (discarded, say) offers Dismiss only, and Open Draft
    /// on it opens nothing: in store mode a missing draft would open a new message.
    @Test func failedRowWithoutItsDraftInTheStore() throws {
        let setup = try SendDeskTests.StoreDesk()
        #expect(try setup.compose().send())
        let send = try #require(try setup.sends().first)
        guard case .send(let draftID) = send.kind else {
            Issue.record("expected a send, got \(send.kind)")
            return
        }
        try setup.store.markFailed(send.id, reason: "The server refused the change.")
        try setup.store.deleteDraft(draftID)
        try setup.show(at: Self.t0)

        let row = try #require(OutboxModel(model: setup.model).rows.first)
        #expect(row.actions(at: Self.t0) == [.dismiss])
        #expect(SendActions(model: setup.model).perform(.openDraft, on: send.id) == nil)
        #expect(try setup.store.snapshot().failedActions.map(\.id) == [send.id], "the row stays for Dismiss")
    }

    /// In store mode the pane reads the store's draft: its first line, and its HTML through the
    /// sanitiser, for the locked-down body view.
    @Test func storePaneReadsTheDraft() throws {
        let setup = try SendDeskTests.StoreDesk()
        #expect(try setup.compose().send())
        let send = try #require(try setup.sends().first)
        guard case .send(let draftID) = send.kind, var draft = try setup.store.draft(draftID) else {
            Issue.record("expected a send with its draft")
            return
        }
        draft.plainText = "\nHi Ana,\n\nThursday works."
        draft.html = "<p>Hi Ana,</p><script>alert(1)</script><p onclick=\"x()\">Thursday works.</p>"
        try setup.store.save(draft)
        try setup.show(at: Self.t0)

        let row = try #require(OutboxModel(model: setup.model).rows.first)
        #expect(row.firstLine == "Hi Ana,")
        #expect(row.to == "To Ana Novak")
        #expect(row.accountName == "iCloud")

        let pane = OutboxPane(row: row, model: setup.model)
        #expect(pane.body == .html(HTMLSanitizer.sanitize(draft.html)))
        guard case .html(let html) = pane.body else {
            Issue.record("expected HTML, got \(pane.body)")
            return
        }
        #expect(!html.contains("script") && !html.contains("onclick"))
    }
}
