import Foundation

/// Command-line options, read from the argument domain of UserDefaults:
/// `-screen <name>` opens a screen directly (the side-by-side check);
/// `-syntheticMessages <n>` adds n generated messages (the 100,000-row check).
struct LaunchOptions {
    let screen: String?
    let syntheticMessageCount: Int

    init(defaults: UserDefaults = .standard) {
        screen = defaults.string(forKey: "screen")
        syntheticMessageCount = max(0, defaults.integer(forKey: "syntheticMessages"))
    }
}
