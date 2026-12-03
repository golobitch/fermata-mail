import FermataCore
import Foundation
import Testing
@testable import Fermata
@testable import FermataScreens

/// Send delay, task 8: the banner's Undo, Edit and Send now, and ⌘Z, go through the send desk
/// (spec section 14). Each test runs on the model `-screen sending` shows, at the fixture instant.
struct SendBannerTests {
    /// MainSending.dc.html: Ana Novak's reply counts down from 0:28, and Eva Petek's is being
    /// tried again.
    static func sendingModel() throws -> AppModel {
        let model = try fixtureModel()
        _ = model.applyLaunch(screen: "sending")
        return model
    }

    /// The send the banner shows.
    static func bannerSend(_ model: AppModel) throws -> WaitingSend {
        let banner = try #require(model.sendDesk.banner(at: model.now, outboxOpen: false))
        return try #require(model.sendDesk.sends.first { $0.id == banner.sendID })
    }

    /// Spec section 14: Undo puts the message back in Drafts, and no window opens.
    @Test func undoOpensNoWindow() throws {
        let model = try Self.sendingModel()
        let send = try Self.bannerSend(model)

        #expect(SendActions(model: model).undoSend() == nil, "no window")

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

    /// Plan call 9: Undo Send (⌘Z) acts on the banner's send, the one that goes first, never on
    /// a later one or one being tried again. With no banner it does nothing.
    @Test func undoSendActsOnTheBannersSend() throws {
        let model = try Self.sendingModel()
        let first = try Self.bannerSend(model)
        let later = OutboxAction(id: UUID(), accountID: FixtureIDs.work, kind: .send(draftID: FixtureIDs.lukaMessage), origin: .user,
                                 needsApproval: false, approvedAt: nil, state: .queued, createdAt: model.now, modifiedAt: model.now,
                                 notBefore: model.now.addingTimeInterval(55))
        model.outbox.insert(later, at: 0)
        let stalled = try #require(model.sendDesk.sends.first { $0.stage == .stalled })
        #expect(try Self.bannerSend(model).id == first.id, "the first to go, whatever the queue order")

        #expect(SendActions(model: model).undoSend() == nil)

        #expect(Set(model.sendDesk.sends.map(\.id)) == [later.id, stalled.id])
        #expect(try Self.bannerSend(model).id == later.id, "the banner moves on to the next")

        #expect(SendActions(model: model).undoSend() == nil)
        #expect(model.sendDesk.sends.map(\.id) == [stalled.id])
        #expect(SendActions(model: model).undoSend() == nil)
        #expect(model.sendDesk.sends.map(\.id) == [stalled.id], "a send being tried again has no Undo")
    }

    /// MainSending.dc.html: Send now ends the wait; in fixture mode the send simply goes.
    @Test func sendNowSaysWhoItWentTo() throws {
        let model = try Self.sendingModel()
        let send = try Self.bannerSend(model)

        SendActions(model: model).sendNow(send.id)

        #expect(!model.outbox.contains { $0.id == send.id })
        #expect(model.sendDesk.line(at: model.now) == "Sent to Ana Novak.")
    }
}
