import FermataCore
import Foundation
import Testing
@testable import FermataScreens

/// Several rows selected in List only (spec section 6, decided by the owner on 2026-12-03):
/// the header's actions act on all of them, Reply and Forward on one, and Split keeps one.
struct MultiSelectTests {
    @Test func theSingleSelectedMessageIsNilWhenSeveralAre() {
        let navigator = Navigator()
        navigator.selectedMessageIDs = [FixtureIDs.anaMessage, FixtureIDs.lukaMessage]
        #expect(navigator.selectedMessageID == nil)

        navigator.selectedMessageID = FixtureIDs.lukaMessage
        #expect(navigator.selectedMessageIDs == [FixtureIDs.lukaMessage])
        navigator.selectedMessageID = nil
        #expect(navigator.selectedMessageIDs.isEmpty)
    }

    /// Return with several selected opens one, and that one becomes the selection.
    @Test func openingSelectsOnlyTheOpenedMessage() {
        let navigator = Navigator()
        navigator.selectedMessageIDs = [FixtureIDs.anaMessage, FixtureIDs.lukaMessage]
        navigator.openMessage(FixtureIDs.lukaMessage)
        #expect(navigator.isMessageOpen)
        #expect(navigator.selectedMessageIDs == [FixtureIDs.lukaMessage])
    }

    @Test func switchingToSplitKeepsTheFirstSelected() throws {
        let model = try fixtureModel()
        model.mailLayout = .list
        model.navigator.selectedMessageIDs = [FixtureIDs.anaMessage, FixtureIDs.lukaMessage]
        model.mailLayout = .list
        #expect(model.navigator.selectedMessageIDs.count == 2, "List only keeps them all")

        model.mailLayout = .split
        #expect(model.navigator.selectedMessageIDs == [FixtureIDs.anaMessage])
    }

    @Test func headerActionsActOnEverySelectedMessage() throws {
        let setup = try MailActionsTests.setUp(count: 3)
        let chosen = [setup.messageIDs[0], setup.messageIDs[2]]
        setup.model.navigator.selectedMessageIDs = chosen
        let actions = MailActions(model: setup.model)
        #expect(actions.selection == chosen)

        actions.toggleFlag()
        actions.archiveSelection()
        actions.snoozeSelection(until: Date().addingTimeInterval(3_600))

        #expect(try setup.queued() == [.flag(messageIDs: chosen, isFlagged: true), .archive(messageIDs: chosen)])
        #expect(try setup.store.snapshot().snoozes.count == 2)
    }

    @Test func replyAndForwardNeedExactlyOne() throws {
        let setup = try MailActionsTests.setUp(count: 2)
        let actions = MailActions(model: setup.model)
        setup.model.navigator.selectedMessageIDs = setup.messageIDs
        #expect(actions.single == nil)

        setup.model.navigator.selectedMessageIDs = [setup.messageIDs[1]]
        #expect(actions.single == setup.messageIDs[1])
    }
}
