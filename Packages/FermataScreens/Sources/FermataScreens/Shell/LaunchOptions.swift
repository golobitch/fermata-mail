import Foundation

/// Command-line options, read from the argument domain of UserDefaults:
/// `-screen <name>` opens a screen directly (the side-by-side check);
/// `-syntheticMessages <n>` adds n generated messages (the 100,000-row check);
/// `-fixtures` runs on the fixture set instead of the store, as `-screen` does. (`-snapshot` alone
/// keeps store mode, so store mode can be checked by snapshot too.)
public struct LaunchOptions {
    public let screen: String?
    public let syntheticMessageCount: Int
    /// Phase 0's fixture data everywhere, and no database is opened (task 1.8).
    public let usesFixtures: Bool

    public init(defaults: UserDefaults = .standard, arguments: [String] = CommandLine.arguments) {
        screen = defaults.string(forKey: "screen")
        syntheticMessageCount = max(0, defaults.integer(forKey: "syntheticMessages"))
        usesFixtures = arguments.contains("-fixtures") || screen != nil
    }
}
