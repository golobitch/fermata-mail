import FermataCore
import Foundation

/// The one line shown in place of a summary that can't be made (spec section 15, "When a summary
/// can't be made"). The spec words them for the Mac; on an iPhone or iPad the line names that
/// device, and its settings app is Settings.
public nonisolated enum SummaryLines {
    /// The device the model runs on, named in the lines and the card's footer (plan, call 12).
    public enum Device: Sendable {
        case mac, iPhone, iPad

        var name: String {
            switch self {
            case .mac: "Mac"
            case .iPhone: "iPhone"
            case .iPad: "iPad"
            }
        }

        var settings: String {
            self == .mac ? "System Settings" : "Settings"
        }
    }

    public static func line(for decline: SummaryDecline, on device: Device) -> String {
        switch decline {
        case .noModel:
            "This \(device.name) has no model for summaries."
        case .turnedOff:
            "Apple Intelligence is turned off on this \(device.name). Turn it on in \(device.settings) to summarise."
        case .notReady:
            "The model on this \(device.name) is still getting ready. Try again later."
        case .language(let language):
            "This thread is in \(SummaryLanguage.englishName(of: language)), which the model on this \(device.name) cannot summarise yet."
        case .failed:
            "The model could not summarise this thread."
        }
    }
}
