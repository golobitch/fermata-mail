import Foundation

/// Command-line options, read from the argument domain of UserDefaults:
/// `-screen <name>` opens a screen directly (the side-by-side check);
/// `-syntheticMessages <n>` adds n generated messages (the 100,000-row check);
/// `-fixtures` runs on the fixture set instead of the store, as `-screen` does. (`-snapshot` alone
/// keeps store mode, so store mode can be checked by snapshot too.)
/// `-mailLayout split|list` shows Mail in that layout for this run and leaves the saved choice
/// alone, so `-screen` and `-snapshot` can capture both layouts.
/// `-theme system|light|dark` shows that theme for this run and leaves the saved choice alone, so
/// snapshots can be taken in both appearances whatever the Mac is set to.
/// `-summaryState <state>`, with `-fixtures`, scripts the stand-in summary model and opens the
/// thread that state shows (`SummaryFixtureState`), for the summary snapshots.
public struct LaunchOptions {
    public let screen: String?
    public let mailLayout: MailLayout?
    public let theme: AppTheme?
    public let syntheticMessageCount: Int
    public let summaryState: SummaryFixtureState?
    /// Phase 0's fixture data everywhere, and no database is opened (task 1.8).
    public let usesFixtures: Bool

    public init(defaults: UserDefaults = .standard, arguments: [String] = CommandLine.arguments) {
        screen = defaults.string(forKey: "screen")
        mailLayout = defaults.string(forKey: "mailLayout").flatMap(MailLayout.init(rawValue:))
        theme = defaults.string(forKey: "theme").flatMap(AppTheme.init(rawValue:))
        syntheticMessageCount = max(0, defaults.integer(forKey: "syntheticMessages"))
        summaryState = defaults.string(forKey: "summaryState").flatMap(SummaryFixtureState.init(rawValue:))
        usesFixtures = arguments.contains("-fixtures") || screen != nil
    }
}
