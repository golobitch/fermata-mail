import FermataCore
import Foundation
import Testing
@testable import FermataScreens

/// Dark mode, DM6 (spec section 13, "Show original"): a darkened email can be shown in its original
/// colours, for this email while Fermata runs, or always for its sender. The words are the mock's
/// (DarkMain.dc.html), word for word.
struct ReadingPaneOriginalTests {
    /// The fixture set's plain email from a person, which the rule darkens, and its newsletter,
    /// which keeps its own colours (as in BodyAppearanceTests).
    static let plainEmail = fixtureID(4, 11)
    static let newsletter = fixtureID(4, 12)
    static let sender = "rok.mlakar@example.test"

    @Test func showOriginalOnlyForDarkenedMailInDark() throws {
        let model = try fixtureModel()
        let dark = try Self.pane(Self.plainEmail, model, .dark)
        #expect(dark.showOriginalLabel == "Show original")
        #expect(dark.bodyChoice == .asTheRuleSays)
        #expect(dark.originalLine == nil && dark.alwaysLabel == nil, "no bar until it is asked for")

        #expect(try Self.pane(Self.plainEmail, model, .light).showOriginalLabel == nil, "nothing changes in light")
        #expect(try Self.pane(Self.newsletter, model, .dark).showOriginalLabel == nil, "already in its own colours")
        // Plain text is darkened too (spec section 13), as Ana's email is in the mock.
        #expect(try Self.pane(FixtureIDs.anaMessage, model, .dark).showOriginalLabel == "Show original")

        // One the rule would darken but darkening can't read is drawn in its own colours with
        // DM5's line, so it has no button either.
        let unreadable = #"<p style="color:var(--ink)">Minutes attached.</p>"#
        #expect(BodyDrawing(ofSanitisedHTML: unreadable, in: .dark) == .ownColours)
        Self.replaceBody(of: Self.plainEmail, with: unreadable, in: model)
        #expect(try Self.pane(Self.plainEmail, model, .dark).showOriginalLabel == nil)

        // A body still on its way has none.
        model.bodyLoader = { _ in }
        model.bodyReader = { _ in nil }
        #expect(try Self.pane(Self.plainEmail, model, .dark).body == .loading)
        #expect(try Self.pane(Self.plainEmail, model, .dark).showOriginalLabel == nil)

        // Nor does a sender's choice change anything in light, or for mail in its own colours.
        let chosen = try fixtureModel()
        chosen.setOriginalColours(true, for: Self.sender)
        chosen.setOriginalColours(true, for: "news@harbournotes.example.test")
        let light = try Self.pane(Self.plainEmail, chosen, .light)
        #expect(light.showOriginalLabel == nil && light.originalLine == nil && light.alwaysLabel == nil && !light.showsOriginal)
        let newsletter = try Self.pane(Self.newsletter, chosen, .dark)
        #expect(newsletter.showOriginalLabel == nil && newsletter.originalLine == nil && !newsletter.showsOriginal)
    }

    @Test func showOriginalThenBackToDark() throws {
        let model = try fixtureModel()
        try Self.pane(Self.plainEmail, model, .dark).toggleOriginal(in: model)

        let original = try Self.pane(Self.plainEmail, model, .dark)
        #expect(original.bodyChoice == .originalForThisEmail)
        #expect(original.showsOriginal)
        #expect(original.showOriginalLabel == "Back to dark")
        #expect(original.originalLine == "Showing this email in its original colours.")
        #expect(original.alwaysLabel == "Always for Rok Mlakar")
        let html = try #require(model.body(of: Self.plainEmail)?.sanitizedHTML)
        #expect(BodyDrawing(ofSanitisedHTML: html, in: .dark) == .darkened)
        #expect(BodyDrawing(ofSanitisedHTML: html, in: .dark).showingOriginal(original.showsOriginal) == .ownColours,
                "drawn as the sender made it, on the light page")
        #expect(model.originalColoursSenders.isEmpty, "this email only")

        // The pane is made again for each message shown: the choice outlives a look at another one.
        #expect(try Self.pane(FixtureIDs.anaMessage, model, .dark).bodyChoice == .asTheRuleSays, "this email only")
        #expect(try Self.pane(Self.plainEmail, model, .dark).bodyChoice == .originalForThisEmail)

        original.toggleOriginal(in: model)
        let dark = try Self.pane(Self.plainEmail, model, .dark)
        #expect(dark.bodyChoice == .asTheRuleSays)
        #expect(!dark.showsOriginal)
        #expect(dark.showOriginalLabel == "Show original")
        #expect(dark.originalLine == nil && dark.alwaysLabel == nil)
        #expect(BodyDrawing(ofSanitisedHTML: html, in: .dark).showingOriginal(dark.showsOriginal) == .darkened)
    }

    @Test func alwaysForSenderThenUndo() throws {
        let model = try fixtureModel()
        try Self.pane(Self.plainEmail, model, .dark).toggleOriginal(in: model)
        try Self.pane(Self.plainEmail, model, .dark).toggleAlways(in: model)

        let always = try Self.pane(Self.plainEmail, model, .dark)
        #expect(always.bodyChoice == .originalForSender)
        #expect(always.showOriginalLabel == "Back to dark")
        #expect(always.originalLine == "Mail from Rok Mlakar now always opens in its original colours.")
        #expect(always.alwaysLabel == "Undo")
        #expect(model.originalColoursSenders == [Self.sender])

        always.toggleAlways(in: model)
        let undone = try Self.pane(Self.plainEmail, model, .dark)
        #expect(undone.bodyChoice == .originalForThisEmail, "the email stays as it is; the bar offers Always again")
        #expect(undone.originalLine == "Showing this email in its original colours.")
        #expect(undone.alwaysLabel == "Always for Rok Mlakar")
        #expect(model.originalColoursSenders.isEmpty)

        // With a store open, the choice is the store's, and the snapshot brings it to the screens,
        // as the remote-content allow list does.
        let stored = try StoredModel()
        try Self.pane(Self.plainEmail, stored.model, .dark).toggleOriginal(in: stored.model)
        try Self.pane(Self.plainEmail, stored.model, .dark).toggleAlways(in: stored.model)
        #expect(try stored.store.showsOriginalColours(for: "Rok.Mlakar@example.test"))
        try stored.receive()
        #expect(stored.model.originalColoursSenders == [Self.sender])
        #expect(try Self.pane(Self.plainEmail, stored.model, .dark).bodyChoice == .originalForSender)
        try Self.pane(Self.plainEmail, stored.model, .dark).toggleAlways(in: stored.model)
        #expect(try !stored.store.showsOriginalColours(for: Self.sender))
        try stored.receive()
        #expect(try Self.pane(Self.plainEmail, stored.model, .dark).bodyChoice == .originalForThisEmail)
    }

    @Test func senderChoiceOpensTheNextEmailInOriginal() throws {
        let model = try fixtureModel()
        let next = try Self.anotherEmail(from: Self.plainEmail, in: model)
        #expect(try Self.pane(next, model, .dark).bodyChoice == .asTheRuleSays)
        try Self.pane(Self.plainEmail, model, .dark).toggleOriginal(in: model)
        try Self.pane(Self.plainEmail, model, .dark).toggleAlways(in: model)

        let opened = try Self.pane(next, model, .dark)
        #expect(opened.bodyChoice == .originalForSender)
        #expect(opened.showsOriginal)
        #expect(opened.showOriginalLabel == "Back to dark")
        #expect(opened.originalLine == "Mail from Rok Mlakar now always opens in its original colours.")
        #expect(opened.alwaysLabel == "Undo")
        #expect(try Self.pane(FixtureIDs.anaMessage, model, .dark).bodyChoice == .asTheRuleSays, "another sender's mail")

        // Back to dark switches this email back, for this run, and leaves the sender's choice.
        opened.toggleOriginal(in: model)
        let back = try Self.pane(next, model, .dark)
        #expect(back.bodyChoice == .asTheRuleSays)
        #expect(back.showOriginalLabel == "Show original")
        #expect(back.originalLine == nil && back.alwaysLabel == nil, "the bar goes")
        #expect(model.originalColoursSenders == [Self.sender])
        #expect(try Self.pane(Self.plainEmail, model, .dark).bodyChoice == .originalForSender)
    }

    /// Q5: the choice for one email lasts while Fermata runs and is not stored.
    @Test func oneEmailChoiceIsNotStored() throws {
        let stored = try StoredModel()
        let before = try stored.test.databaseFiles()
        try Self.pane(Self.plainEmail, stored.model, .dark).toggleOriginal(in: stored.model)
        #expect(try Self.pane(Self.plainEmail, stored.model, .dark).bodyChoice == .originalForThisEmail)

        #expect(try stored.test.databaseFiles() == before, "nothing is written")
        try stored.receive()
        #expect(try Self.pane(Self.plainEmail, stored.model, .dark).bodyChoice == .originalForThisEmail, "a snapshot keeps it")
        let relaunched = try StoredModel(on: stored.test)
        #expect(try Self.pane(Self.plainEmail, relaunched.model, .dark).bodyChoice == .asTheRuleSays, "a relaunch starts as the rule says")
    }

    static func pane(_ id: Message.ID, _ model: AppModel, _ appearance: Appearance) throws -> ReadingPaneModel {
        try #require(ReadingPaneModel(messageID: id, model: model, appearance: appearance))
    }

    static func replaceBody(of id: Message.ID, with html: String, in model: AppModel) {
        model.bodies.removeAll { $0.messageID == id }
        model.bodies.append(MessageBody(id: UUID(), messageID: id, plainText: nil, sanitizedHTML: html))
    }

    /// Another message from the same sender, its address in other letters, with the same plain
    /// body: the next email they send.
    static func anotherEmail(from id: Message.ID, in model: AppModel) throws -> Message.ID {
        let first = try #require(model.messages.first { $0.id == id })
        let body = try #require(model.body(of: id))
        let next = Message(id: UUID(), accountID: first.accountID, threadID: first.threadID, mailboxIDs: first.mailboxIDs,
                           providerID: "next", messageIDHeader: "<next@example.test>",
                           from: EmailAddress(name: first.from.name, address: first.from.address.uppercased()),
                           to: first.to, cc: first.cc, subject: "Re: " + first.subject, snippet: first.snippet,
                           date: first.date, isRead: false, isFlagged: false)
        model.messages.append(next)
        model.bodies.append(MessageBody(id: UUID(), messageID: next.id, plainText: body.plainText, sanitizedHTML: body.sanitizedHTML))
        return next.id
    }
}

/// The fixture model in store mode on a test store, which holds no mail: each snapshot reaches it
/// as the store feed brings it, with the fixture mail and its bodies kept on screen.
private struct StoredModel {
    let test: TestController
    let model: AppModel
    private let bodies: [MessageBody]

    var store: MailStore { test.controller.store }

    /// `test` is a store already used: a relaunch on it.
    init(on test: TestController? = nil) throws {
        self.test = try test ?? TestController()
        model = try fixtureModel()
        let bodies = model.bodies
        self.bodies = bodies
        model.syncController = self.test.controller
        model.bodyReader = { id in bodies.first { $0.messageID == id } }
        try receive()
    }

    func receive() throws {
        var mail = try store.snapshot()
        mail.accounts = model.accounts
        mail.mailboxes = model.mailboxes
        mail.threads = model.threads
        mail.messages = model.messages
        mail.bodiedMessageIDs = Set(bodies.map(\.messageID))
        model.apply(mail)
    }
}
