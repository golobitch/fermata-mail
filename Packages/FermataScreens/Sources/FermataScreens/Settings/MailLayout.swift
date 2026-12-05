import FermataCore
import Foundation
import Observation

/// The Mail screen's two layouts (spec section 6, decided by the owner on 2026-12-03).
public nonisolated enum MailLayout: String, CaseIterable, Hashable, Sendable {
    /// The list beside the reading pane (Main.dc.html).
    case split
    /// One line per message across the window; an opened message takes the list's place
    /// (MainCompact.dc.html).
    case list

    /// The card's name in Settings › Appearance (Appearance.dc.html).
    public var title: String {
        switch self {
        case .split: "Split"
        case .list: "List only"
        }
    }

    /// The line under the card's name.
    public var summary: String {
        switch self {
        case .split: "The list beside the open email. Each email shows its sender, subject and first line."
        case .list: "One line per email, so more fit on screen. Opening an email takes the place of the list."
        }
    }

    /// The note under both cards while this layout is chosen.
    public var settingsNote: String {
        let note = "Applies to every mailbox. The Today rail stays on the right in both layouts."
        switch self {
        case .split: return note
        case .list: return note + " Back to mail now opens the list."
        }
    }
}

/// Where preferences are kept. The app passes `UserDefaultsPreferenceStore`; tests pass
/// `MemoryPreferenceStore`, so no test reads or writes the app's real defaults.
public protocol PreferenceStore: AnyObject {
    func string(forKey key: String) -> String?
    func set(_ value: String, forKey key: String)
}

public final class UserDefaultsPreferenceStore: PreferenceStore {
    private let defaults: UserDefaults

    public init(_ defaults: UserDefaults) {
        self.defaults = defaults
    }

    public func string(forKey key: String) -> String? { defaults.string(forKey: key) }
    public func set(_ value: String, forKey key: String) { defaults.set(value, forKey: key) }
}

public final class MemoryPreferenceStore: PreferenceStore {
    public private(set) var values: [String: String]

    public init(_ values: [String: String] = [:]) {
        self.values = values
    }

    public func string(forKey key: String) -> String? { values[key] }
    public func set(_ value: String, forKey key: String) { values[key] = value }
}

/// How the app looks, as opposed to what it holds: kept in UserDefaults on this Mac, never in
/// the store, and not synced (spec section 9, "Mail layout"; spec section 13, "The setting").
@Observable public final class AppPreferences {
    static let mailLayoutKey = "appearance.mailLayout"
    static let themeKey = "appearance.theme"
    static let sendDelayKey = "compose.sendDelay"
    static let summaryLanguageKey = "summaries.language"
    static let summariseOnOpenKey = "summaries.onOpen"

    @ObservationIgnored private let store: PreferenceStore

    /// Split unless List only was chosen. Saved as soon as it changes.
    public var mailLayout: MailLayout {
        didSet { store.set(mailLayout.rawValue, forKey: Self.mailLayoutKey) }
    }

    /// System unless Light or Dark was chosen. Saved as soon as it changes.
    public var theme: AppTheme {
        didSet { store.set(theme.rawValue, forKey: Self.themeKey) }
    }

    /// How long a sent message waits before it goes. Ten seconds unless another was chosen.
    /// Saved as soon as it changes, as the number of seconds.
    public var sendDelay: SendDelay {
        didSet { store.set(String(sendDelay.rawValue), forKey: Self.sendDelayKey) }
    }

    /// The language summaries are written in, as a language code; nil is "Same as the thread"
    /// (spec section 15, "Language"). Saved as soon as it changes, "" for Same as the thread.
    public var summaryLanguage: String? {
        didSet { store.set(summaryLanguage ?? "", forKey: Self.summaryLanguageKey) }
    }

    /// Whether opening a thread of more than 200 unquoted words summarises it (spec section 15,
    /// "The control"; the owner, 2026-12-05). On unless turned off. Saved as soon as it changes,
    /// "on" or "off".
    public var summariseOnOpen: Bool {
        didSet { store.set(summariseOnOpen ? "on" : "off", forKey: Self.summariseOnOpenKey) }
    }

    /// `forcedMailLayout` and `forcedTheme` (the `-mailLayout` and `-theme` launch options) are
    /// shown for this run and not saved.
    public init(store: PreferenceStore, forcedMailLayout: MailLayout? = nil, forcedTheme: AppTheme? = nil) {
        self.store = store
        mailLayout = forcedMailLayout
            ?? store.string(forKey: Self.mailLayoutKey).flatMap(MailLayout.init(rawValue:))
            ?? .split
        theme = forcedTheme
            ?? store.string(forKey: Self.themeKey).flatMap(AppTheme.init(rawValue:))
            ?? .system
        sendDelay = store.string(forKey: Self.sendDelayKey).flatMap(Int.init).flatMap(SendDelay.init(rawValue:))
            ?? SendDelay(rawValue: Policy.defaultSendDelay) ?? .tenSeconds
        summaryLanguage = store.string(forKey: Self.summaryLanguageKey).flatMap { $0.isEmpty ? nil : $0 }
        summariseOnOpen = store.string(forKey: Self.summariseOnOpenKey) != "off"
    }
}
