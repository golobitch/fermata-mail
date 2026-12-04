import FermataCore
import FermataFixtures
import Foundation

/// `-summaryState <state>` with `-fixtures`: what the stand-in model does, and which thread the
/// pane opens, so `-snapshot` can capture each state of the card (plan, call 14).
public nonisolated enum SummaryFixtureState: String, CaseIterable, Sendable {
    /// The Pricing thread with its card.
    case summary
    /// "Summarise", before it is clicked.
    case ready
    /// "Summarising 6 messages on this Mac…": the stand-in never answers.
    case working
    case noModel, turnedOff, notReady
    /// The Slovenian thread, declined.
    case language
    /// The model failed or refused.
    case failed
    /// The hostile email, with the stand-in obeying it (RF-S-1).
    case injection

    /// The stand-in, scripted for the state.
    public func model() -> StandInSummaryModel {
        switch self {
        case .summary, .ready, .language: StandInSummaryModel()
        case .working: StandInSummaryModel(gate: SummaryGate())
        case .noModel: StandInSummaryModel(availability: .noModel)
        case .turnedOff: StandInSummaryModel(availability: .turnedOff)
        case .notReady: StandInSummaryModel(availability: .notReady)
        case .failed: StandInSummaryModel(answer: { _ in .failure(.refused(reason: "the stand-in refuses, for -summaryState failed")) })
        case .injection: StandInSummaryModel(answer: StandInSummaryModel.obeyingAnswer)
        }
    }

    /// The thread the pane opens.
    public var thread: MailThread.ID {
        switch self {
        case .language: SummaryFixtures.slovenianThread
        case .injection: SummaryFixtures.hostileThread
        default: SummaryFixtures.pricingThread
        }
    }

    /// Every state but `ready` is a click on "Summarise", made at launch.
    public var summarisesAtLaunch: Bool { self != .ready }
}
