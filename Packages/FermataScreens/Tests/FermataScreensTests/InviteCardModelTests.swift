import FermataCore
import Testing
@testable import FermataScreens

/// The invite card is its own component with its own tests (spec section 6).
struct InviteCardModelTests {
    @Test func anasInvitation() throws {
        let model = try fixtureModel()
        let card = try #require(InviteCardModel(messageID: FixtureIDs.anaMessage, model: model))
        #expect(card.dateTitle == "Thursday 3 December")
        #expect(card.timeAndPlace == "14:00 – 15:00 · Room Triglav and video")
        #expect(card.summary == "5 invited · 2 accepted · goes to your Work calendar")
        #expect(card.clash == "Overlaps your 1:1 with Luka at 14:30. You are both free at 15:00.")
        #expect(card.proposeLabel == "Propose 15:00")
        #expect(card.timelineTitle == "Your Thursday afternoon")
        #expect(card.timeline == [
            TimelineBlock(kind: .event(title: "Lunch with Hana", colorHex: "#F09A1A"),
                          start: model.at("2026-12-03 13:00"), end: model.at("2026-12-03 13:45"), slot: OverlapSlot(column: 0, columnCount: 1)),
            TimelineBlock(kind: .invite,
                          start: model.at("2026-12-03 14:00"), end: model.at("2026-12-03 15:00"), slot: OverlapSlot(column: 0, columnCount: 2)),
            TimelineBlock(kind: .event(title: "1:1 Luka", colorHex: "#3B6FE0"),
                          start: model.at("2026-12-03 14:30"), end: model.at("2026-12-03 15:00"), slot: OverlapSlot(column: 1, columnCount: 2)),
            TimelineBlock(kind: .free(label: "Free until 16:00"),
                          start: model.at("2026-12-03 15:00"), end: model.at("2026-12-03 16:00"), slot: OverlapSlot(column: 0, columnCount: 1)),
        ])
    }

    @Test func aMessageWithoutAnInvitationHasNoCard() throws {
        #expect(InviteCardModel(messageID: FixtureIDs.lukaMessage, model: try fixtureModel()) == nil)
    }
}
