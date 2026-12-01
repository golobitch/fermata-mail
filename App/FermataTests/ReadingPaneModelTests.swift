import FermataCore
import Testing
@testable import Fermata

struct ReadingPaneModelTests {
    @Test func anasInvitation() throws {
        let model = try fixtureModel()
        let pane = try #require(ReadingPaneModel(messageID: FixtureIDs.anaMessage, model: model))
        #expect(pane.subject == "Q1 roadmap review")
        #expect(pane.senderName == "Ana Novak")
        #expect(pane.initials == "AN")
        #expect(pane.recipientsLine == "to you, Luka Zupan, Hana Kos and 2 more")
        #expect(pane.dateLabel == "Today, 09:42")
        #expect(pane.paragraphs.count == 4)
        #expect(pane.paragraphs.first == "Hi all,")
        #expect(pane.replyPlaceholder == "Reply to Ana…")
        #expect(pane.sendingFrom == "Sending from Work")
        #expect(pane.invite != nil)
    }

    @Test func messageWithoutABodyShowsItsSnippet() throws {
        let model = try fixtureModel()
        let pane = try #require(ReadingPaneModel(messageID: FixtureIDs.lukaMessage, model: model))
        #expect(pane.paragraphs == ["Went through the second draft. Two sections still read like a spec sheet."])
        #expect(pane.invite == nil)
    }
}
