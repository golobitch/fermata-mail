import FermataCore
import Foundation
import Testing
@testable import FermataScreens

struct EventInspectorModelTests {
    private func event(_ title: String, _ model: AppModel) throws -> Event.ID {
        try #require(model.events.first { $0.title == title }).id
    }

    @Test func theInvitation() throws {
        let model = try fixtureModel()
        let inspector = try #require(EventInspectorModel(eventID: try event("Q1 roadmap review", model), model: model))
        #expect(inspector.statusPill == "Awaiting your reply")
        #expect(inspector.title == "Q1 roadmap review")
        #expect(inspector.when == "Thursday 3 December, 14:00 – 15:00")
        #expect(inspector.place == "Room Triglav and video · Work calendar")
        #expect(inspector.showsRSVP)
        #expect(inspector.clash == "Overlaps your 1:1 with Luka at 14:30. You are both free at 15:00.")
        #expect(inspector.people == [
            .init(initials: "AN", name: "Ana Novak", status: "Organiser"),
            .init(initials: "LZ", name: "Luka Zupan", status: "Accepted"),
            .init(initials: "NV", name: "Nik Vidmar", status: "Accepted"),
            .init(initials: "HK", name: "Hana Kos", status: "No reply"),
            .init(initials: "EP", name: "Eva Petek", status: "No reply"),
            .init(initials: "You", name: "You", status: "No reply"),
        ])
        #expect(inspector.thread == .init(sender: "Ana Novak", detail: "Today 09:42 · 1 message", messageID: FixtureIDs.anaMessage))
    }

    @Test func anOrdinaryEvent() throws {
        let model = try fixtureModel()
        let inspector = try #require(EventInspectorModel(eventID: try event("Design review", model), model: model))
        #expect(inspector.statusPill == nil)
        #expect(inspector.place == "Room Soča · Work calendar")
        #expect(!inspector.showsRSVP)
        #expect(inspector.clash == nil)
        #expect(inspector.people.isEmpty)
        #expect(inspector.thread == nil)
    }
}
