import AppKit
import Sparkle

/// Check for Updates (owner's decision, 2026-12-02; spec section 9). Sparkle installs a newer
/// release in place. It doesn't start until the person first asks, and it never looks on its
/// own: Info.plist turns automatic checks off. The feed and the signing key are there too.
@Observable
final class Updates {
    private let controller = SPUStandardUpdaterController(startingUpdater: false, updaterDelegate: nil, userDriverDelegate: nil)
    @ObservationIgnored private var observation: NSKeyValueObservation?
    private(set) var hasStarted = false
    /// False while a check or an install is under way.
    private(set) var canCheck = true

    /// Starts Sparkle. Throws when the app isn't set up for updates, as before the key is added.
    func start() throws {
        guard !hasStarted else { return }
        let updater = controller.updater
        try updater.start()
        hasStarted = true
        // Sparkle reports on the main thread.
        observation = updater.observe(\.canCheckForUpdates, options: [.initial, .new]) { [weak self] updater, _ in
            MainActor.assumeIsolated { self?.canCheck = updater.canCheckForUpdates }
        }
    }

    /// Looks for a newer release now; Sparkle's own windows take it from there.
    func check() {
        do {
            try start()
        } catch {
            let alert = NSAlert()
            alert.messageText = "Fermata can't check for updates"
            alert.informativeText = error.localizedDescription
            alert.runModal()
            return
        }
        controller.checkForUpdates(nil)
    }
}
