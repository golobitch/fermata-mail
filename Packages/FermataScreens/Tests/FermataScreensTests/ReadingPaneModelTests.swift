import FermataCore
import Foundation
import Testing
@testable import FermataScreens

struct ReadingPaneModelTests {
    @Test func anasInvitation() throws {
        let model = try fixtureModel()
        let pane = try #require(ReadingPaneModel(messageID: FixtureIDs.anaMessage, model: model, appearance: .light))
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

    /// Store mode reads a body from the store when it is shown; snapshots only name which
    /// messages have one (final review, I5).
    @Test func storeModeReadsTheBodyWhenShown() throws {
        let model = try fixtureModel()
        let message = try #require(model.messages.first { $0.id == FixtureIDs.lukaMessage })
        let body = MessageBody(id: UUID(), messageID: message.id, plainText: "From the store.", sanitizedHTML: nil)
        model.bodyLoader = { _ in }
        model.bodyReader = { $0 == message.id ? body : nil }
        model.apply(MailSnapshot(accounts: model.accounts, mailboxes: model.mailboxes, threads: model.threads, messages: model.messages,
                                 bodiedMessageIDs: [], attachments: [], snoozes: []))
        #expect(try #require(ReadingPaneModel(messageID: message.id, model: model, appearance: .light)).body == .loading)

        model.apply(MailSnapshot(accounts: model.accounts, mailboxes: model.mailboxes, threads: model.threads, messages: model.messages,
                                 bodiedMessageIDs: [message.id], attachments: [], snoozes: []))
        #expect(try #require(ReadingPaneModel(messageID: message.id, model: model, appearance: .light)).body == .paragraphs(["From the store."]))
    }

    @Test func messageWithoutABodyShowsItsSnippet() throws {
        let model = try fixtureModel()
        let pane = try #require(ReadingPaneModel(messageID: FixtureIDs.lukaMessage, model: model, appearance: .light))
        #expect(pane.paragraphs == ["Went through the second draft. Two sections still read like a spec sheet."])
        #expect(pane.invite == nil)
    }
}
