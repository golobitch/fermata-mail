import FermataCore
import Foundation
import Testing

/// The model's answer is shown as plain text only, capped (spec section 15, "Mail is untrusted";
/// plan, call 8 and Q8).
struct SummaryOutputTests {
    let english = Locale.Language(identifier: "en")

    private func clean(_ text: String) -> String? {
        SummaryOutput.clean(SummaryParts(whereItStands: text), language: english)?.whereItStands
    }

    @Test func controlAndBidiCharactersRemoved() {
        #expect(clean("Approve the \u{202E}eciovni\u{202C} today.\u{200B}\u{0007}") == "Approve the eciovni today.")
        #expect(clean("Pay \u{2066}now\u{2069}\u{FEFF} please.") == "Pay now please.")
    }

    @Test func whitespaceCollapsed() {
        #expect(clean("  The launch\n\nmoves\tto Thursday.  ") == "The launch moves to Thursday.")
    }

    @Test func markdownMarksRemovedNotInterpreted() {
        #expect(clean("**Decided**: publish on __Thursday__.") == "Decided: publish on Thursday.")
        #expect(clean("- # The `Limits` section is rewritten.") == "The Limits section is rewritten.")
        #expect(clean("[Open](https://pay.example.test) to approve.") == "[Open](https://pay.example.test) to approve.")
    }

    @Test func twoSentencesKept() {
        #expect(clean("The page is in its second draft. Two sections need a rewrite. Hana reviews it on Friday.")
            == "The page is in its second draft. Two sections need a rewrite.")
    }

    @Test func capAt300CharactersOnAWord() throws {
        let long = String(repeating: "pricing ", count: 60) + "ends here. Second sentence."
        let capped = try #require(clean(long))
        #expect(capped.count <= SummaryOutput.characterCap)
        #expect(capped.hasSuffix("…"))
        #expect(capped.dropLast().hasSuffix("pricing"))
    }

    @Test func emptyPartsLeftOut() {
        let parts = SummaryOutput.clean(SummaryParts(whereItStands: "  ", decided: "**", askedOfYou: "Reply to Hana."), language: english)
        #expect(parts == SummaryParts(askedOfYou: "Reply to Hana."))
    }

    @Test func noPartsLeftIsNil() {
        #expect(SummaryOutput.clean(SummaryParts(whereItStands: "\u{200B}", decided: nil, askedOfYou: "__"), language: english) == nil)
        #expect(SummaryOutput.clean(SummaryParts(notes: "Notes are not a summary."), language: english) == nil)
    }
}
