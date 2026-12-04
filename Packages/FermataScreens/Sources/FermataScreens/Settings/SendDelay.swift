import FermataCore

/// How long a sent message waits on this Mac before it goes (spec section 14).
public nonisolated enum SendDelay: Int, CaseIterable, Hashable, Sendable {
    case off = 0
    case tenSeconds = 10
    case thirtySeconds = 30
    case oneMinute = 60
    case twoMinutes = 120

    /// The choice's name in Settings › Compose.
    public var title: String {
        switch self {
        case .off: "Off"
        case .tenSeconds: "10 seconds"
        case .thirtySeconds: "30 seconds"
        case .oneMinute: "1 minute"
        case .twoMinutes: "2 minutes"
        }
    }

    /// The line under the choices (ComposeSettings.dc.html's `delayLine`).
    public var settingsLine: String {
        switch self {
        case .off: return "Mail is sent the moment you click Send. There is no undo."
        case .tenSeconds, .thirtySeconds, .oneMinute, .twoMinutes: return "After you click Send, the message waits \(waitWords) on this Mac. Until then you can undo it, edit it or send it at once."
        }
    }

    /// The Compose window's footer, after "Draft saved to Work · ".
    public var footerNote: String {
        switch self {
        case .off: "sends at once"
        case .tenSeconds, .thirtySeconds: "undo send \(rawValue) s"
        case .oneMinute: "undo send 1 min"
        case .twoMinutes: "undo send 2 min"
        }
    }

    /// The approved banner's wait, as in "Sending from Work in a minute."
    public var approvalWait: String {
        switch self {
        case .off: "now"
        case .tenSeconds, .thirtySeconds: "in \(rawValue) seconds"
        case .oneMinute, .twoMinutes: "in \(waitWords)"
        }
    }

    private var waitWords: String {
        switch self {
        case .off: "now"
        case .tenSeconds: "10 seconds"
        case .thirtySeconds: "30 seconds"
        case .oneMinute: "a minute"
        case .twoMinutes: "2 minutes"
        }
    }
}
