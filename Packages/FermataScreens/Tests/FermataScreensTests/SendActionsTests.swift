import FermataCore
import Foundation
import Testing
@testable import FermataScreens

/// Send delay, task 8: the banner's Undo, Edit and Send now go through the send desk (spec
/// section 14), on the model `-screen sending` shows, at the fixture instant.
struct SendActionsTests {
    /// MainSending.dc.html: Ana Novak's reply counts down from 0:28.
    static func sendingModel() throws -> AppModel {
        let model = try fixtureModel()
        _ = model.applyLaunch(screen: "sending")
        return model
    }

    /// The send the banner shows at the model's instant.
    static func bannerSend(_ model: AppModel) throws -> WaitingSend {
        let banner = try #require(model.sendDesk.banner(at: model.now, outboxOpen: false))
        return try #require(model.sendDesk.sends.first { $0.id == banner.sendID })
    }

    /// A second send from Work, counting down until `seconds` after the fixture instant.
    static func addSend(to model: AppModel, dueIn seconds: TimeInterval) -> OutboxAction {
        let send = OutboxAction(id: UUID(), accountID: FixtureIDs.work, kind: .send(draftID: FixtureIDs.lukaMessage), origin: .user,
                                needsApproval: false, approvedAt: nil, state: .queued, createdAt: model.now, modifiedAt: model.now,
                                notBefore: model.now.addingTimeInterval(seconds))
        model.outbox.insert(send, at: 0)
        return send
    }

    /// Spec section 14: Undo puts the message back in Drafts. It answers with no draft, so no
    /// window opens.
    @Test func undoGoesThroughTheDesk() throws {
        let model = try Self.sendingModel()
        let send = try Self.bannerSend(model)

        SendActions(model: model).undo(send.id)

        #expect(!model.outbox.contains { $0.id == send.id }, "taken back through the desk")
        #expect(model.sendDesk.line(at: model.now) == "Back in Drafts. Nothing was sent.")
        #expect(model.sendDesk.banner(at: model.now, outboxOpen: false) == nil)
    }

    /// Spec section 14: Edit takes the send back and opens its draft in a Compose window.
    @Test func editOpensTheDraftsComposeWindow() throws {
        let model = try Self.sendingModel()
        let send = try Self.bannerSend(model)

        #expect(SendActions(model: model).edit(send.id) == send.draftID)

        #expect(!model.outbox.contains { $0.id == send.id })
        #expect(model.sendDesk.line(at: model.now) == nil, "the window is the answer")
    }

    /// Undo, and ⌘Z on it, act on the send the banner shows, even when the click lands after its
    /// 0:00 and before the next frame. It wins, or says the message was already sent; it never
    /// takes back the next send, and never does nothing.
    @Test func undoActsOnTheSendTheBannerShows() throws {
        let model = try Self.sendingModel()
        let drawn = try Self.bannerSend(model)
        let next = Self.addSend(to: model, dueIn: 55)
        #expect(try Self.bannerSend(model).id == drawn.id, "the first to go, whatever the queue order")
        model.now = model.now.addingTimeInterval(29)
        #expect(model.sendDesk.banner(at: model.now, outboxOpen: false)?.sendID == next.id, "what is counting at the click")

        SendActions(model: model).undo(drawn.id)

        #expect(model.sendDesk.sends.map(\.id) == [next.id], "the drawn send was taken back, the next one wasn't")
        #expect(model.sendDesk.line(at: model.now) == "Back in Drafts. Nothing was sent.")

        let started = try Self.sendingModel()
        let going = try Self.bannerSend(started)
        let later = Self.addSend(to: started, dueIn: 55)
        let index = try #require(started.outbox.firstIndex { $0.id == going.id })
        started.now = started.now.addingTimeInterval(29)
        started.outbox[index].state = .running

        SendActions(model: started).undo(going.id)

        #expect(started.sendDesk.line(at: started.now) == "“Re: Q1 roadmap review” was already sent.")
        #expect(started.outbox.contains { $0.id == later.id }, "the next send waits on")
    }

    /// MainSending.dc.html: Send now ends the wait; in fixture mode the send simply goes.
    @Test func sendNowSaysWhoItWentTo() throws {
        let model = try Self.sendingModel()
        let send = try Self.bannerSend(model)

        SendActions(model: model).sendNow(send.id)

        #expect(!model.outbox.contains { $0.id == send.id })
        #expect(model.sendDesk.line(at: model.now) == "Sent to Ana Novak.")
    }

    // MARK: Opening a draft (R23)

    /// A draft with no send waiting opens as it is, and the desk takes nothing back.
    @Test func draftWithNoWaitingSendOpens() throws {
        let model = try Self.sendingModel()
        let outbox = model.outbox

        #expect(SendActions(model: model).draftToOpen(FixtureIDs.lukaMessage) == FixtureIDs.lukaMessage)

        #expect(model.outbox == outbox)
        #expect(model.sendDesk.line == nil)
    }

    /// A waiting send's draft (its server copy in Drafts, say) opens only through Edit, so the
    /// send never reads a draft being typed in. While the send waits, Edit wins.
    @Test func waitingSendsDraftOpensThroughEdit() throws {
        let model = try Self.sendingModel()
        let send = try Self.bannerSend(model)

        #expect(SendActions(model: model).draftToOpen(send.draftID) == send.draftID)

        #expect(!model.outbox.contains { $0.id == send.id }, "taken back before the draft opens")
        #expect(model.sendDesk.line == nil, "the window is the answer")
    }

    /// Once the send has begun to go, Edit loses: nothing opens, and the line says so.
    @Test func begunSendsDraftOpensNothing() throws {
        let model = try Self.sendingModel()
        let send = try Self.bannerSend(model)
        let index = try #require(model.outbox.firstIndex { $0.id == send.id })
        model.outbox[index].state = .running

        #expect(SendActions(model: model).draftToOpen(send.draftID) == nil)

        #expect(model.outbox.contains { $0.id == send.id }, "the send goes on")
        #expect(model.sendDesk.line(at: model.now) == "“Re: Q1 roadmap review” was already sent.")
    }

    /// With the store: Edit withdraws the queued send, or loses to the runner's claim.
    @Test func storeDraftOpensThroughEdit() throws {
        let setup = try SendDeskTests.StoreDesk()
        let actions = SendActions(model: setup.model)
        #expect(try setup.compose().send())
        let waiting = try #require(try setup.sends().first)
        guard case .send(let draftID) = waiting.kind else {
            Issue.record("expected a send, got \(waiting.kind)")
            return
        }
        try setup.show(at: waiting.createdAt)

        #expect(actions.draftToOpen(draftID) == draftID)
        #expect(try setup.sends().isEmpty, "withdrawn in the store")

        #expect(try setup.compose(subject: "Next").send())
        let next = try #require(try setup.sends().first)
        guard case .send(let nextDraftID) = next.kind, let due = next.notBefore else {
            Issue.record("expected a send with a due time, got \(next)")
            return
        }
        #expect(try setup.store.claimNext(account: setup.account.id, now: due)?.id == next.id)
        try setup.show(at: due)

        #expect(actions.draftToOpen(nextDraftID) == nil, "the runner has it")
        #expect(try setup.sends().map(\.id) == [next.id])
        #expect(setup.desk.line == "“Next” was already sent.")
    }
}
