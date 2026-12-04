import FermataCore
import Foundation
import Testing
@testable import FermataScreens

/// Every line of the control, the card and its one-line states, word for word from spec section
/// 15 and `MainSummary.dc.html` (plan, calls 10 and 12), for a named device.
struct SummaryCardModelTests {
    let mac = SummaryCardModel(device: .mac)
    let iPhone = SummaryCardModel(device: .iPhone)
    let parts = SummaryParts(
        whereItStands: "The prices match the contract.", decided: "The prices stay as they are.",
        askedOfYou: "Luka wants Limits and Add-ons rewritten by Wednesday.")

    @Test func macLinesWordForWord() {
        #expect(mac.summarise == "Summarise")
        #expect(mac.hide == "Hide summary")
        #expect(mac.menuSummarise == "Summarise")
        #expect(mac.menuHide == "Hide Summary")
        #expect(mac.working(6) == "Summarising 6 messages on this Mac…")
        #expect(mac.footer == "Written by the model on this Mac. Nothing left the Mac. A summary can be wrong; the messages are the record.")

        let card = mac.card(parts, covering: 6, of: 6)
        #expect(card.header == "Summary of 6 messages")
        #expect(card.rows == [
            .init(label: "Where it stands", text: "The prices match the contract."),
            .init(label: "Decided", text: "The prices stay as they are."),
            .init(label: "Asked of you", text: "Luka wants Limits and Add-ons rewritten by Wednesday."),
        ])
        #expect(card.footer == mac.footer)

        #expect(mac.line(for: .noModel) == "This Mac has no model for summaries.")
        #expect(mac.line(for: .turnedOff) == "Apple Intelligence is turned off on this Mac. Turn it on in System Settings to summarise.")
        #expect(mac.line(for: .notReady) == "The model on this Mac is still getting ready. Try again later.")
        #expect(mac.line(for: .failed) == "The model could not summarise this thread.")
    }

    @Test func iPhoneLinesNameTheiPhone() {
        #expect(iPhone.working(6) == "Summarising 6 messages on this iPhone…")
        #expect(iPhone.footer
            == "Written by the model on this iPhone. Nothing left the iPhone. A summary can be wrong; the messages are the record.")
        #expect(iPhone.card(parts, covering: 6, of: 6).footer == iPhone.footer)
        #expect(iPhone.line(for: .noModel) == "This iPhone has no model for summaries.")
        #expect(iPhone.line(for: .turnedOff) == "Apple Intelligence is turned off on this iPhone. Turn it on in Settings to summarise.")
        #expect(iPhone.line(for: .notReady) == "The model on this iPhone is still getting ready. Try again later.")
        #expect(iPhone.line(for: .failed) == "The model could not summarise this thread.")
        #expect(SummaryCardModel(device: .iPad).working(2) == "Summarising 2 messages on this iPad…")
    }

    @Test func languageLineNamesTheLanguage() {
        #expect(mac.line(for: .language(Locale.Language(identifier: "sl")))
            == "This thread is in Slovenian, which the model on this Mac cannot summarise yet.")
        #expect(mac.line(for: .language(Locale.Language(identifier: "hr")))
            == "This thread is in Croatian, which the model on this Mac cannot summarise yet.")
        #expect(iPhone.line(for: .language(Locale.Language(identifier: "sl")))
            == "This thread is in Slovenian, which the model on this iPhone cannot summarise yet.")
    }

    /// Q3: a message whose text couldn't be fetched is left out, and the header says so.
    @Test func headersForWholeAndPartialCoverage() {
        #expect(mac.card(parts, covering: 6, of: 6).header == "Summary of 6 messages")
        #expect(mac.card(parts, covering: 5, of: 6).header == "Summary of 5 of 6 messages")
        #expect(mac.card(parts, covering: 1, of: 1).header == "Summary of 1 message")
        #expect(mac.card(parts, covering: 1, of: 2).header == "Summary of 1 of 2 messages")
        #expect(mac.working(1) == "Summarising 1 message on this Mac…")
    }

    /// Section 15: each part is left out when the thread gives nothing for it.
    @Test func partsLeftOutAreNotRows() {
        let card = mac.card(SummaryParts(whereItStands: "Waiting on legal.", askedOfYou: "Nothing yet."), covering: 2, of: 2)
        #expect(card.rows.map(\.label) == ["Where it stands", "Asked of you"])
        let notes = mac.card(SummaryParts(whereItStands: "Waiting on legal.", notes: "A part's notes."), covering: 2, of: 2)
        #expect(notes.rows.map(\.label) == ["Where it stands"], "notes are the model's working, never a row")
    }

    /// Call 10: the toolbar control and the Message menu's item follow the state. Absent at 200
    /// unquoted words or fewer; "Hide summary", drawn pressed, while the card shows; off while a
    /// summary is being made, since asking again does nothing.
    @Test func controlFollowsTheState() {
        let summarise = SummaryCardModel.Control(action: .summarise, title: "Summarise", menuTitle: "Summarise", isPressed: false, isEnabled: true)
        #expect(mac.control(for: .absent) == nil)
        for state in [SummaryCardState.ready, .hidden, .cannot(mac.line(for: .failed))] {
            #expect(mac.control(for: state) == summarise, "\(state)")
        }
        #expect(mac.control(for: .working(messageCount: 6))
            == SummaryCardModel.Control(action: .summarise, title: "Summarise", menuTitle: "Summarise", isPressed: false, isEnabled: false))
        #expect(mac.control(for: .shown(mac.card(parts, covering: 6, of: 6)))
            == SummaryCardModel.Control(action: .hide, title: "Hide summary", menuTitle: "Hide Summary", isPressed: true, isEnabled: true))
    }
}
