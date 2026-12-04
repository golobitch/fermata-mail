import FermataCore
import Foundation
import Testing
@testable import FermataScreens

/// The one line shown when a summary can't be made, word for word from spec section 15; on an
/// iPhone or iPad the line names that device.
struct SummaryLinesTests {
    let slovenian = Locale.Language(identifier: "sl")

    @Test func macLines() {
        #expect(SummaryLines.line(for: .noModel, on: .mac) == "This Mac has no model for summaries.")
        #expect(SummaryLines.line(for: .turnedOff, on: .mac)
            == "Apple Intelligence is turned off on this Mac. Turn it on in System Settings to summarise.")
        #expect(SummaryLines.line(for: .notReady, on: .mac) == "The model on this Mac is still getting ready. Try again later.")
        #expect(SummaryLines.line(for: .language(slovenian), on: .mac)
            == "This thread is in Slovenian, which the model on this Mac cannot summarise yet.")
        #expect(SummaryLines.line(for: .failed, on: .mac) == "The model could not summarise this thread.")
    }

    @Test func iPhoneLinesNameTheiPhone() {
        #expect(SummaryLines.line(for: .noModel, on: .iPhone) == "This iPhone has no model for summaries.")
        #expect(SummaryLines.line(for: .turnedOff, on: .iPhone)
            == "Apple Intelligence is turned off on this iPhone. Turn it on in Settings to summarise.")
        #expect(SummaryLines.line(for: .language(slovenian), on: .iPad)
            == "This thread is in Slovenian, which the model on this iPad cannot summarise yet.")
    }
}
