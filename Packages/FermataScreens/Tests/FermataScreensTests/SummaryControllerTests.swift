import FermataCore
import FermataFixtures
import Foundation
import Testing
@testable import FermataScreens

/// The logic behind "Summarise" and the card (spec section 15; plan, task S6): one run at a time,
/// only when asked, stopped when you leave the thread, kept until the thread changes.
struct SummaryControllerTests {
    typealias Item = SummaryTestMail.Item
    let mail: SummaryTestMail
    let hana = SummaryTestMail.hana
    let luka = SummaryTestMail.luka
    let lines = SummaryCardModel(device: .mac)

    init() throws {
        mail = try SummaryTestMail()
    }

    private func make(
        _ model: StandInSummaryModel = StandInSummaryModel(), mail: SummaryTestMail? = nil, language: SummaryLanguageSetting? = nil,
        requestBody: @escaping (Message.ID) -> Void = { _ in }, bodyWait: Duration = .milliseconds(100),
        onOpen: Bool = false, settle: Duration = .zero
    ) -> SummaryController {
        let mail = mail ?? self.mail
        return SummaryController(
            model: model, mail: StoreSummaryMail(mail.summaries, requestBody: requestBody, bodyWait: bodyWait),
            language: language, summarisesOnOpen: { onOpen }, settle: settle, device: .mac, now: { SummaryTestMail.start })
    }

    /// A two-message thread of 250 words each.
    private func pricing() throws -> SummaryTestMail.Thread {
        try mail.thread("Pricing page copy", [.from(hana, SummaryTestMail.words(250)), .from(luka, SummaryTestMail.words(250, seed: 3))])
    }

    private var plainCard: SummaryCard {
        lines.card(StandInSummaryModel.plainParts, covering: 2, of: 2)
    }

    // MARK: The control

    @Test func absentAtTwoHundredWordsReadyAbove() throws {
        let short = try mail.thread("Short", [.from(hana, SummaryTestMail.words(120)), .from(luka, SummaryTestMail.words(80, seed: 5))])
        let long = try mail.thread("Long", [.from(hana, SummaryTestMail.words(120)), .from(luka, SummaryTestMail.words(81, seed: 5))])
        // Q3: only stored text counts; a message whose text hasn't arrived adds no words.
        let waiting = try mail.thread("Waiting", [.from(hana, SummaryTestMail.words(150)), .from(luka, nil)])
        let controller = make()
        #expect(controller.state(forThreadOf: short.latest) == .absent)
        #expect(controller.state(forThreadOf: long.latest) == .ready)
        #expect(controller.state(forThreadOf: long.messages[0]) == .ready, "every message of the thread has its card")
        #expect(controller.state(forThreadOf: waiting.latest) == .absent)
        #expect(controller.state(forThreadOf: UUID()) == .absent, "a message the store doesn't hold")
    }

    @Test func summariseShowsWorkingThenCard() async throws {
        let pricing = try pricing()
        let gate = SummaryGate()
        let model = StandInSummaryModel(gate: gate)
        let controller = make(model)

        controller.shown(pricing.latest)
        let run = try #require(controller.summarise(threadOf: pricing.latest))
        #expect(controller.state(forThreadOf: pricing.latest) == .working(messageCount: 2))
        gate.open()
        await run.value

        #expect(controller.state(forThreadOf: pricing.latest) == .shown(plainCard))
        let kept = try #require(try mail.summaries.summary(of: pricing.id))
        #expect(kept.messageIDs == pricing.messages.sorted())
        #expect(kept.language.languageCode == "en")
        #expect(kept.madeAt == SummaryTestMail.start)
        #expect(await model.requests.count == 1)
    }

    @Test func hideThenSummariseShowsAgainWithoutTheModel() async throws {
        let pricing = try pricing()
        let model = StandInSummaryModel()
        let controller = make(model)
        controller.shown(pricing.latest)
        await controller.summarise(threadOf: pricing.latest)?.value

        controller.hide(threadOf: pricing.latest)
        #expect(controller.state(forThreadOf: pricing.latest) == .hidden)
        #expect(try mail.summaries.summary(of: pricing.id)?.isHidden == true, "kept with the summary (Q5)")

        #expect(controller.summarise(threadOf: pricing.latest) == nil, "no run: the kept summary shows")
        #expect(controller.state(forThreadOf: pricing.latest) == .shown(plainCard))
        #expect(try mail.summaries.summary(of: pricing.id)?.isHidden == false)
        #expect(await model.requests.count == 1)
    }

    /// Call 10: the toolbar control and the Message menu's item do what the control says.
    @Test func controlActsOnTheThread() async throws {
        let pricing = try pricing()
        let controller = make()
        controller.shown(pricing.latest)
        let summarise = try #require(controller.control(forThreadOf: pricing.latest))
        #expect(summarise.action == .summarise)
        await controller.perform(summarise.action, threadOf: pricing.latest)?.value
        #expect(controller.state(forThreadOf: pricing.latest) == .shown(plainCard))

        let hide = try #require(controller.control(forThreadOf: pricing.messages[0]), "any message of the thread")
        #expect(hide.action == .hide && hide.isPressed)
        #expect(controller.perform(hide.action, threadOf: pricing.messages[0]) == nil)
        #expect(controller.state(forThreadOf: pricing.latest) == .hidden)
    }

    /// Q5: the card shows by itself on return, and after a relaunch; a hidden one stays hidden.
    @Test func keptSummaryShowsOnReturn() async throws {
        let pricing = try pricing()
        let other = try mail.thread("Other", [.from(hana, SummaryTestMail.words(300))])
        let first = make()
        first.shown(pricing.latest)
        await first.summarise(threadOf: pricing.latest)?.value
        first.shown(other.latest)
        first.shown(pricing.latest)
        #expect(first.state(forThreadOf: pricing.latest) == .shown(plainCard))

        let model = StandInSummaryModel()
        let relaunched = make(model, mail: try mail.reopened())
        #expect(relaunched.state(forThreadOf: pricing.latest) == .shown(plainCard))
        relaunched.hide(threadOf: pricing.latest)
        #expect(make(model, mail: try mail.reopened()).state(forThreadOf: pricing.latest) == .hidden)
        #expect(await model.requests.isEmpty)
    }

    // MARK: Leaving, and one run at a time

    /// RF-S-6: selecting a message of another thread stops the run; nothing is kept, and the new
    /// message's card is its own.
    @Test func leavingCancelsAndKeepsNothing() async throws {
        let pricing = try pricing()
        let other = try mail.thread("Other", [.from(hana, SummaryTestMail.words(300))])
        let gate = SummaryGate()
        let controller = make(StandInSummaryModel(gate: gate))

        controller.shown(pricing.latest)
        let run = try #require(controller.summarise(threadOf: pricing.latest))
        controller.shown(other.latest)
        #expect(controller.state(forThreadOf: other.latest) == .ready)
        #expect(controller.state(forThreadOf: pricing.latest) == .ready)
        gate.open()
        await run.value

        #expect(try mail.summaries.summary(of: pricing.id) == nil)
        #expect(controller.state(forThreadOf: pricing.latest) == .ready, "Summarise on return starts again")
        #expect(controller.state(forThreadOf: other.latest) == .ready)
    }

    @Test func leavingForNothingCancelsToo() async throws {
        let pricing = try pricing()
        let gate = SummaryGate()
        let controller = make(StandInSummaryModel(gate: gate))
        controller.shown(pricing.latest)
        let run = try #require(controller.summarise(threadOf: pricing.latest))
        controller.shown(nil)
        gate.open()
        await run.value
        #expect(try mail.summaries.summary(of: pricing.id) == nil)
    }

    /// The pane still shows the thread's card, so the run goes on.
    @Test func anotherMessageOfTheThreadKeepsTheRun() async throws {
        let pricing = try pricing()
        let gate = SummaryGate()
        let controller = make(StandInSummaryModel(gate: gate))
        controller.shown(pricing.latest)
        let run = try #require(controller.summarise(threadOf: pricing.latest))
        controller.shown(pricing.messages[0])
        #expect(controller.state(forThreadOf: pricing.messages[0]) == .working(messageCount: 2))
        gate.open()
        await run.value
        #expect(try mail.summaries.summary(of: pricing.id) != nil)
    }

    @Test func noSecondRunWhileOneIsWorking() async throws {
        let pricing = try pricing()
        let other = try mail.thread("Other", [.from(hana, SummaryTestMail.words(300))])
        let gate = SummaryGate()
        let model = StandInSummaryModel(gate: gate)
        let controller = make(model)

        controller.shown(pricing.latest)
        let run = try #require(controller.summarise(threadOf: pricing.latest))
        #expect(controller.summarise(threadOf: pricing.latest) == nil)
        #expect(controller.summarise(threadOf: other.latest) == nil)
        gate.open()
        await run.value
        #expect(await model.requests.count == 1)
        #expect(try mail.summaries.summary(of: other.id) == nil)
    }

    /// Spec section 15: with "Summarise when a thread opens" off, Fermata never makes a summary on
    /// its own.
    @Test func neverRunsWithoutAsking() async throws {
        let pricing = try pricing()
        let other = try mail.thread("Other", [.from(hana, SummaryTestMail.words(300))])
        let model = StandInSummaryModel()
        let controller = make(model)

        // Opening and selecting.
        for message in pricing.messages + other.messages {
            controller.shown(message)
            _ = controller.state(forThreadOf: message)
        }
        // Sync arriving.
        try mail.add(.from(luka, SummaryTestMail.words(240, seed: 7)), to: pricing, subject: "Pricing page copy")
        _ = controller.state(forThreadOf: pricing.latest)
        // A relaunch.
        let relaunched = make(model, mail: try mail.reopened())
        relaunched.shown(pricing.latest)
        _ = relaunched.state(forThreadOf: pricing.latest)

        try await Task.sleep(for: .milliseconds(100))
        #expect(await model.requests.isEmpty)
    }

    /// Section 15: the old summary is dropped when the thread gains a message.
    @Test func cardGoesWhenTheThreadGainsAMessage() async throws {
        var pricing = try pricing()
        let controller = make()
        controller.shown(pricing.latest)
        await controller.summarise(threadOf: pricing.latest)?.value
        pricing = try mail.add(.from(luka, SummaryTestMail.words(240, seed: 7)), to: pricing, subject: "Pricing page copy")
        #expect(controller.state(forThreadOf: pricing.latest) == .ready)
    }

    // MARK: Text not stored yet (Q3)

    @Test func missingBodiesAreFetchedFirst() async throws {
        let pricing = try mail.thread("Pricing page copy", [.from(hana, SummaryTestMail.words(250)), .from(luka, nil)])
        let model = StandInSummaryModel()
        var asked: [Message.ID] = []
        let mail = mail
        let controller = make(model, requestBody: { id in
            asked.append(id)
            try? mail.storeText("Luka agrees and asks for the Limits section by Wednesday.", of: id)
        }, bodyWait: .seconds(5))

        controller.shown(pricing.latest)
        await controller.summarise(threadOf: pricing.latest)?.value

        #expect(asked == [pricing.latest])
        let request = try #require(await model.requests.first)
        #expect(request.prompt.contains("Luka agrees and asks for the Limits section by Wednesday."), "fetched before the model was asked")
        #expect(controller.state(forThreadOf: pricing.latest) == .shown(lines.card(StandInSummaryModel.plainParts, covering: 2, of: 2)))
    }

    @Test func offlineSummarisesWhatIsStored() async throws {
        let pricing = try mail.thread("Pricing page copy", [.from(hana, SummaryTestMail.words(250)), .from(luka, nil)])
        let controller = make(requestBody: { _ in }, bodyWait: .milliseconds(100))

        controller.shown(pricing.latest)
        await controller.summarise(threadOf: pricing.latest)?.value

        let card = lines.card(StandInSummaryModel.plainParts, covering: 1, of: 2)
        #expect(card.header == "Summary of 1 of 2 messages")
        #expect(controller.state(forThreadOf: pricing.latest) == .shown(card))
        #expect(try mail.summaries.summary(of: pricing.id)?.messageIDs == [pricing.messages[0]])
    }

    // MARK: When a summary can't be made

    @Test func cannotLinesForEachDecline() async throws {
        let pricing = try pricing()
        for (availability, decline) in [(SummaryAvailability.noModel, SummaryDecline.noModel), (.turnedOff, .turnedOff), (.notReady, .notReady)] {
            let model = StandInSummaryModel(availability: availability)
            let controller = make(model)
            controller.shown(pricing.latest)
            await controller.summarise(threadOf: pricing.latest)?.value
            #expect(controller.state(forThreadOf: pricing.latest) == .cannot(lines.line(for: decline)))
            #expect(await model.requests.isEmpty)
        }

        let slovenian = try mail.fixtureThread(SummaryFixtures.slovenianThread)
        let reader = make()
        reader.shown(slovenian.latest)
        await reader.summarise(threadOf: slovenian.latest)?.value
        #expect(reader.state(forThreadOf: slovenian.latest)
            == .cannot("This thread is in Slovenian, which the model on this Mac cannot summarise yet."))

        let failing = StandInSummaryModel(answer: { _ in .failure(.refused(reason: "guardrail")) })
        let refused = make(failing)
        refused.shown(pricing.latest)
        await refused.summarise(threadOf: pricing.latest)?.value
        #expect(refused.state(forThreadOf: pricing.latest) == .cannot("The model could not summarise this thread."))
        #expect(try mail.summaries.summary(of: pricing.id) == nil)
        try await Task.sleep(for: .milliseconds(50))
        #expect(await failing.requests.count == 1, "Fermata does not retry by itself")
    }

    @Test func cannotLineGoesWhenYouLeave() async throws {
        let pricing = try pricing()
        let other = try mail.thread("Other", [.from(hana, SummaryTestMail.words(300))])
        let controller = make(StandInSummaryModel(availability: .notReady))
        controller.shown(pricing.latest)
        await controller.summarise(threadOf: pricing.latest)?.value
        controller.shown(other.latest)
        controller.shown(pricing.latest)
        #expect(controller.state(forThreadOf: pricing.latest) == .ready)
    }

    // MARK: The language (S4b)

    @Test func chosenLanguageIsPassedToTheSummariser() async throws {
        let pricing = try pricing()
        let setting = SummaryLanguageSetting(preferences: AppPreferences(store: MemoryPreferenceStore()))
        setting.chosen = .init(code: "de")
        let model = StandInSummaryModel()
        let controller = make(model, language: setting)
        controller.shown(pricing.latest)
        await controller.summarise(threadOf: pricing.latest)?.value
        #expect(try #require(await model.requests.first).instructions.contains("Write in German."))
        #expect(try mail.summaries.summary(of: pricing.id)?.language.languageCode == "de")
        #expect(controller.state(forThreadOf: pricing.latest) == .shown(plainCard))
    }

    /// Section 15: a kept summary in another language than the one now chosen is not shown;
    /// "Summarise" makes a new one, which replaces it.
    @Test func keptSummaryInAnotherLanguageIsNotShown() async throws {
        let pricing = try pricing()
        let german = ThreadSummary(
            id: UUID(), threadID: pricing.id, messageIDs: pricing.messages, parts: SummaryParts(whereItStands: "Die Preise stimmen."),
            language: Locale.Language(identifier: "de"), isHidden: false, madeAt: SummaryTestMail.start)
        #expect(try mail.summaries.keep(german, startedFrom: Set(pricing.messages)))
        let setting = SummaryLanguageSetting(preferences: AppPreferences(store: MemoryPreferenceStore()))
        let model = StandInSummaryModel()
        let controller = make(model, language: setting)

        #expect(controller.state(forThreadOf: pricing.latest) == .ready, "Same as the thread: this English thread's summary is English")
        setting.chosen = .init(code: "de")
        #expect(controller.state(forThreadOf: pricing.latest) == .shown(lines.card(german.parts, covering: 2, of: 2)))
        setting.chosen = .sameAsTheThread

        controller.shown(pricing.latest)
        await controller.summarise(threadOf: pricing.latest)?.value
        #expect(await model.requests.count == 1)
        let kept = try #require(try mail.summaries.summary(of: pricing.id))
        #expect(kept.language.languageCode == "en")
        #expect(kept.parts == StandInSummaryModel.plainParts)
        #expect(controller.state(forThreadOf: pricing.latest) == .shown(plainCard))
    }

    /// Section 15: if the chosen language is no longer one the model handles, the summary is
    /// written in the thread's language, and that one shows.
    @Test func chosenLanguageTheModelDropsShowsTheThreadsOwn() async throws {
        let pricing = try pricing()
        let setting = SummaryLanguageSetting(preferences: AppPreferences(store: MemoryPreferenceStore()))
        setting.chosen = .init(code: "fi")
        let model = StandInSummaryModel()
        await setting.load(from: model)
        let controller = make(model, language: setting)
        controller.shown(pricing.latest)
        await controller.summarise(threadOf: pricing.latest)?.value
        #expect(try mail.summaries.summary(of: pricing.id)?.language.languageCode == "en")
        #expect(controller.state(forThreadOf: pricing.latest) == .shown(plainCard))
    }

    // MARK: Summarising when a thread opens (owner, 2026-12-05)

    @Test func openingWaitsHalfASecond() {
        #expect(SummaryController.openingSettle == .milliseconds(500))
    }

    /// With the setting on, opening a long thread summarises it, as "Summarise" would.
    @Test func openingALongThreadSummarisesIt() async throws {
        let pricing = try pricing()
        let model = StandInSummaryModel()
        let controller = make(model, onOpen: true)
        await controller.shown(pricing.latest)?.value
        #expect(controller.state(forThreadOf: pricing.latest) == .shown(plainCard))
        #expect(try mail.summaries.summary(of: pricing.id)?.messageIDs == pricing.messages.sorted())
        #expect(await model.requests.count == 1)
    }

    /// Only where "Summarise" would make one: not at 200 unquoted words or fewer, and not over a
    /// kept summary. A card you hid stays hidden; a kept one shows without the model.
    @Test func openingRunsOnlyWhereSummariseWould() async throws {
        let short = try mail.thread("Short", [.from(hana, SummaryTestMail.words(120)), .from(luka, SummaryTestMail.words(80, seed: 5))])
        let pricing = try pricing()
        let model = StandInSummaryModel()
        let controller = make(model, onOpen: true)
        await controller.shown(short.latest)?.value
        #expect(await model.requests.isEmpty, "200 unquoted words or fewer")

        await controller.shown(pricing.latest)?.value
        controller.hide(threadOf: pricing.latest)
        await controller.shown(short.latest)?.value
        await controller.shown(pricing.latest)?.value
        #expect(controller.state(forThreadOf: pricing.latest) == .hidden, "a card you hid stays hidden")

        controller.summarise(threadOf: pricing.latest)
        await controller.shown(short.latest)?.value
        await controller.shown(pricing.latest)?.value
        #expect(controller.state(forThreadOf: pricing.latest) == .shown(plainCard))
        #expect(await model.requests.count == 1, "a kept summary shows without the model")
    }

    /// Arrowing down the list summarises only where you stop: a thread left before it settles
    /// starts nothing.
    @Test func threadLeftBeforeItSettlesStartsNothing() async throws {
        let pricing = try pricing()
        let other = try mail.thread("Other", [.from(hana, SummaryTestMail.words(300))])
        let model = StandInSummaryModel()
        let controller = make(model, onOpen: true, settle: .milliseconds(100))
        let passed = controller.shown(pricing.latest)
        let stopped = controller.shown(other.latest)
        await passed?.value
        await stopped?.value
        #expect(try mail.summaries.summary(of: pricing.id) == nil)
        #expect(try mail.summaries.summary(of: other.id) != nil, "where you stopped")
        #expect(await model.requests.count == 1)
    }

    /// Another message of the same thread is the same thread: what its opening started goes on.
    @Test func anotherMessageOfTheThreadKeepsTheOpening() async throws {
        let pricing = try pricing()
        let model = StandInSummaryModel()
        let controller = make(model, onOpen: true, settle: .milliseconds(50))
        let opening = controller.shown(pricing.messages[0])
        #expect(controller.shown(pricing.latest) == nil)
        await opening?.value
        #expect(controller.state(forThreadOf: pricing.latest) == .shown(plainCard))
        #expect(await model.requests.count == 1)
    }

    /// RF-S-6 holds for a summary the opening started: leaving stops it and nothing is kept.
    @Test func leavingStopsASummaryTheOpeningStarted() async throws {
        let pricing = try pricing()
        let short = try mail.thread("Short", [.from(hana, SummaryTestMail.words(120))])
        let gate = SummaryGate()
        let controller = make(StandInSummaryModel(gate: gate), onOpen: true)
        let opening = controller.shown(pricing.latest)
        var turns = 0
        while controller.state(forThreadOf: pricing.latest) != .working(messageCount: 2), turns < 1000 {
            await Task.yield()
            turns += 1
        }
        #expect(controller.state(forThreadOf: pricing.latest) == .working(messageCount: 2))
        controller.shown(short.latest)
        gate.open()
        await opening?.value
        #expect(try mail.summaries.summary(of: pricing.id) == nil)
        #expect(controller.state(forThreadOf: pricing.latest) == .ready)
    }

    /// The owner, 2026-12-05: a summary the opening can't make is not announced. Nothing shows,
    /// "Summarise" stays and says why when pressed, and opening the thread again doesn't try again
    /// until the thread changes.
    @Test func openingThatCantSummariseStaysQuiet() async throws {
        var pricing = try pricing()
        let other = try mail.thread("Other", [.from(hana, SummaryTestMail.words(300))])
        let failing = StandInSummaryModel(answer: { _ in .failure(.refused(reason: "guardrail")) })
        let controller = make(failing, onOpen: true)
        await controller.shown(pricing.latest)?.value
        #expect(controller.state(forThreadOf: pricing.latest) == .ready)
        #expect(await failing.requests.count == 1)

        await controller.shown(other.latest)?.value
        await controller.shown(pricing.latest)?.value
        #expect(await failing.requests.count == 2, "pricing isn't tried again; other is tried once")

        await controller.summarise(threadOf: pricing.latest)?.value
        #expect(controller.state(forThreadOf: pricing.latest) == .cannot("The model could not summarise this thread."))
        #expect(await failing.requests.count == 3)

        pricing = try mail.add(.from(luka, SummaryTestMail.words(240, seed: 7)), to: pricing, subject: "Pricing page copy")
        await controller.shown(other.latest)?.value
        await controller.shown(pricing.latest)?.value
        #expect(await failing.requests.count == 4, "the thread changed")
        #expect(controller.state(forThreadOf: pricing.latest) == .ready)
    }

    /// A model that wasn't ready, or was turned off, is asked again at the next opening: asking
    /// costs nothing, and the answer changes without the thread changing.
    @Test func openingTriesAgainOnceTheModelIsReady() async throws {
        let pricing = try pricing()
        let short = try mail.thread("Short", [.from(hana, SummaryTestMail.words(120))])
        let model = ReadyLater(StandInSummaryModel())
        let controller = SummaryController(
            model: model, mail: StoreSummaryMail(mail.summaries), summarisesOnOpen: { true }, settle: .zero, device: .mac)
        await controller.shown(pricing.latest)?.value
        #expect(controller.state(forThreadOf: pricing.latest) == .ready)

        await model.makeReady()
        await controller.shown(short.latest)?.value
        await controller.shown(pricing.latest)?.value
        #expect(controller.state(forThreadOf: pricing.latest) == .shown(plainCard))
    }

    /// "Summarise" pressed while the thread settles: its line stays, and the opening adds nothing.
    @Test func openingLeavesALineYouAskedFor() async throws {
        let pricing = try pricing()
        let controller = make(StandInSummaryModel(availability: .turnedOff), onOpen: true, settle: .milliseconds(100))
        let opening = controller.shown(pricing.latest)
        await controller.summarise(threadOf: pricing.latest)?.value
        #expect(controller.state(forThreadOf: pricing.latest) == .cannot(lines.line(for: .turnedOff)))
        await opening?.value
        #expect(controller.state(forThreadOf: pricing.latest) == .cannot(lines.line(for: .turnedOff)))
    }

    @Test func openingWithoutTheModelOrTheLanguageStaysQuiet() async throws {
        let pricing = try pricing()
        let turnedOff = make(StandInSummaryModel(availability: .turnedOff), onOpen: true)
        await turnedOff.shown(pricing.latest)?.value
        #expect(turnedOff.state(forThreadOf: pricing.latest) == .ready)

        let slovenian = try mail.fixtureThread(SummaryFixtures.slovenianThread)
        let reader = make(onOpen: true)
        await reader.shown(slovenian.latest)?.value
        #expect(reader.state(forThreadOf: slovenian.latest) == .ready)
    }

    // MARK: The final review

    /// I1: a message the summary read goes to Trash, so a summary made now would leave it out.
    /// The kept card no longer says what the thread holds.
    @Test func trashingAMessageItReadDropsTheCard() async throws {
        let pricing = try pricing()
        let controller = make()
        controller.shown(pricing.latest)
        await controller.summarise(threadOf: pricing.latest)?.value
        #expect(controller.state(forThreadOf: pricing.latest) == .shown(plainCard))

        try mail.trash(pricing.messages[0])
        #expect(controller.state(forThreadOf: pricing.latest) == .ready)
    }

    /// I1, the same check: a summary made while a text was missing covers fewer messages than one
    /// made now would. Once the text arrives the partial card goes, so "Summarise" can make a
    /// whole one; before, "Hide summary" was all it offered (review M1).
    @Test func aTextArrivingLaterDropsThePartialCard() async throws {
        let pricing = try mail.thread("Pricing page copy", [.from(hana, SummaryTestMail.words(250)), .from(luka, nil)])
        let controller = make(requestBody: { _ in }, bodyWait: .milliseconds(100))
        controller.shown(pricing.latest)
        await controller.summarise(threadOf: pricing.latest)?.value
        #expect(controller.state(forThreadOf: pricing.latest) == .shown(lines.card(StandInSummaryModel.plainParts, covering: 1, of: 2)))

        try mail.storeText(SummaryTestMail.words(100, seed: 5), of: pricing.latest)
        #expect(controller.state(forThreadOf: pricing.latest) == .ready)
    }

    /// I2: a reply you start is saved to Drafts and joins the thread. A summary never reads a
    /// draft, so one in the thread neither stops a summary being kept nor drops its card.
    @Test func aDraftLeavesTheSummary() async throws {
        let pricing = try pricing()
        let you = EmailAddress(name: "Nina Kralj", address: mail.account.address)
        let controller = make()
        try mail.add(.from(you, "Thanks, I'll rewrite both."), to: pricing, subject: "Pricing page copy", in: mail.drafts)
        controller.shown(pricing.latest)
        await controller.summarise(threadOf: pricing.latest)?.value
        #expect(controller.state(forThreadOf: pricing.latest) == .shown(plainCard))

        try mail.add(.from(you, "Thanks, I'll rewrite both by Wednesday."), to: pricing, subject: "Pricing page copy", in: mail.drafts)
        #expect(controller.state(forThreadOf: pricing.latest) == .shown(plainCard))
    }

    /// I3: "Summarise" runs only for the thread on screen, so the Message menu can't start one
    /// for a selection the pane doesn't show (List only's list).
    @Test func runsOnlyForTheThreadOnScreen() async throws {
        let pricing = try pricing()
        let other = try mail.thread("Other", [.from(hana, SummaryTestMail.words(300))])
        let model = StandInSummaryModel()
        let controller = make(model)
        #expect(controller.shownMessage == nil)
        #expect(controller.summarise(threadOf: pricing.latest) == nil, "nothing on screen")
        controller.shown(other.latest)
        #expect(controller.summarise(threadOf: pricing.latest) == nil, "another thread on screen")

        controller.shown(pricing.messages[0])
        #expect(controller.shownMessage == pricing.messages[0])
        await controller.summarise(threadOf: pricing.latest)?.value
        #expect(controller.state(forThreadOf: pricing.latest) == .shown(plainCard))
        controller.shown(nil)
        #expect(controller.shownMessage == nil)
        #expect(await model.requests.count == 1)
    }

    /// I4: the card's state is read each time the pane is drawn, and the mail changes with every
    /// sync. The thread is read again only when it changes, not when another one does.
    @Test func readsAThreadAgainOnlyWhenItChanges() throws {
        let waiting = try mail.thread("Waiting", [.from(hana, SummaryTestMail.words(150)), .from(luka, nil)])
        let counting = CountingMail(StoreSummaryMail(mail.summaries))
        let controller = SummaryController(model: StandInSummaryModel(), mail: counting, device: .mac)
        #expect(controller.state(forThreadOf: waiting.latest) == .absent)
        #expect(controller.state(forThreadOf: waiting.latest) == .absent)
        #expect(counting.materialReads == 1)

        try mail.thread("Other", [.from(hana, SummaryTestMail.words(300))])
        counting.revision += 1
        #expect(controller.state(forThreadOf: waiting.latest) == .absent)
        #expect(counting.materialReads == 1, "another thread changed")

        try mail.storeText(SummaryTestMail.words(100, seed: 5), of: waiting.latest)
        counting.revision += 1
        #expect(controller.state(forThreadOf: waiting.latest) == .ready, "its text arrived")
        #expect(counting.materialReads == 2)
    }
}

/// Apple's model while it is still getting ready: not ready until `makeReady()`.
private actor ReadyLater: SummaryModel {
    let inner: StandInSummaryModel
    private var isReady = false

    init(_ inner: StandInSummaryModel) {
        self.inner = inner
    }

    func makeReady() { isReady = true }

    func name() async -> String { await inner.name() }
    func availability() async -> SummaryAvailability { isReady ? await inner.availability() : .notReady }
    func supports(_ language: Locale.Language) async -> Bool { await inner.supports(language) }
    func languages() async -> Set<Locale.Language> { await inner.languages() }
    func contextSize() async throws(SummaryModelError) -> Int { try await inner.contextSize() }
    func tokenCount(of request: SummaryRequest) async throws(SummaryModelError) -> Int { try await inner.tokenCount(of: request) }

    func respond(to request: SummaryRequest, answerLimit: Int) async throws(SummaryModelError) -> SummaryParts {
        try await inner.respond(to: request, answerLimit: answerLimit)
    }
}

/// The store, counting how often a thread is read in full (final review I4).
private final class CountingMail: SummaryMail {
    let inner: StoreSummaryMail
    var revision = 1
    private(set) var materialReads = 0

    init(_ inner: StoreSummaryMail) {
        self.inner = inner
    }

    func thread(of message: Message.ID) -> MailThread.ID? { inner.thread(of: message) }
    func readingKey(of thread: MailThread.ID) -> AnyHashable? { inner.readingKey(of: thread) }

    func material(of thread: MailThread.ID) -> SummaryMaterial? {
        materialReads += 1
        return inner.material(of: thread)
    }

    func summary(of thread: MailThread.ID) -> ThreadSummary? { inner.summary(of: thread) }
    func keep(_ summary: ThreadSummary, startedFrom: Set<Message.ID>) -> Bool { inner.keep(summary, startedFrom: startedFrom) }
    func setHidden(_ hidden: Bool, for thread: MailThread.ID) { inner.setHidden(hidden, for: thread) }
    func fetchTexts(of messages: [Message.ID]) async { await inner.fetchTexts(of: messages) }
}
