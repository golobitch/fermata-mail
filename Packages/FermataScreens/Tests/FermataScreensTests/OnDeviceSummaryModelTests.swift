import FermataCore
import Foundation
// The one test file allowed to import Foundation Models, next to `OnDeviceSummaryModel.swift`
// (`scripts/check.sh`): it builds the framework's own values to check how they are read.
import FoundationModels
import Testing
@testable import FermataScreens

/// How the wrapper reads Apple's model (spec section 15). The framework's availability and error
/// values have public initialisers, so these run without Apple Intelligence.
struct OnDeviceSummaryModelTests {
    @Test func availabilityMaps() {
        #expect(OnDeviceSummaryModel.summaryAvailability(.available) == .available)
        #expect(OnDeviceSummaryModel.summaryAvailability(.unavailable(.deviceNotEligible)) == .noModel)
        #expect(OnDeviceSummaryModel.summaryAvailability(.unavailable(.appleIntelligenceNotEnabled)) == .turnedOff)
        #expect(OnDeviceSummaryModel.summaryAvailability(.unavailable(.modelNotReady)) == .notReady)
    }

    @Test func refusalsMapToRefused() {
        let guardrail = OnDeviceSummaryModel.summaryError(LanguageModelError.guardrailViolation(.init(debugDescription: "unsafe content")))
        #expect(guardrail == .refused(reason: "guardrail violation: unsafe content"))
        let refusal = OnDeviceSummaryModel.summaryError(LanguageModelError.refusal(.init(explanation: "No.", debugDescription: "declined")))
        #expect(refusal == .refused(reason: "refusal: declined"))
    }

    @Test func unsupportedLanguageMaps() {
        let error = LanguageModelError.unsupportedLanguageOrLocale(.init(languageCode: "sl", debugDescription: "sl"))
        #expect(OnDeviceSummaryModel.summaryError(error) == .unsupportedLanguage)
    }

    @Test func everythingElseFails() {
        let errors: [any Error] = [
            LanguageModelError.contextSizeExceeded(.init(contextSize: 4_096, tokenCount: 5_000, debugDescription: "too long")),
            LanguageModelError.timeout(.init(debugDescription: "slow")),
            LanguageModelError.rateLimited(.init(resetDate: nil, debugDescription: "busy")),
            SystemLanguageModel.Error.assetsUnavailable(.init(debugDescription: "gone")),
            CocoaError(.fileNoSuchFile),
        ]
        for error in errors {
            guard case .failed(let reason) = OnDeviceSummaryModel.summaryError(error) else {
                Issue.record("\(error) should fail")
                continue
            }
            #expect(!reason.isEmpty)
        }
    }

    @Test func languageBecomesALocale() {
        #expect(OnDeviceSummaryModel.locale(for: Locale.Language(identifier: "sl")).language.languageCode == "sl")
        #expect(OnDeviceSummaryModel.locale(for: Locale.Language(identifier: "en-GB")).language.languageCode == "en")
    }

    /// The model says first whether anything was agreed, and whether anything is asked of the
    /// reader. A "no" leaves that part out, whatever it wrote there (spec section 15).
    @Test func partsWithNothingBehindThemAreLeftOut() {
        let nothingAgreed = ThreadAnswer(
            whereItStands: "The invoice for the add-on work is due.", agreedOnSomething: false, decided: "No decision was made in the thread.",
            askedSomethingOfReader: true, askedOfYou: "Settle the invoice this week.")
        #expect(OnDeviceSummaryModel.parts(of: nothingAgreed)
            == SummaryParts(whereItStands: "The invoice for the add-on work is due.", askedOfYou: "Settle the invoice this week."))
        let nothingAsked = ThreadAnswer(
            whereItStands: "The page is ready.", agreedOnSomething: true, decided: "It goes live on Thursday.",
            askedSomethingOfReader: false, askedOfYou: "Nothing is asked of you.")
        #expect(OnDeviceSummaryModel.parts(of: nothingAsked)
            == SummaryParts(whereItStands: "The page is ready.", decided: "It goes live on Thursday."))
    }
}
