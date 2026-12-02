import Foundation
import Security
import Testing
@testable import Fermata

/// Check for Updates (owner's decision, 2026-12-02; spec section 9): Sparkle installs a newer
/// release in place, and Fermata looks for one only when the person asks.
struct UpdatesTests {
    private static let info = Bundle.main.infoDictionary ?? [:]
    private nonisolated static var publicKey: String {
        Bundle.main.object(forInfoDictionaryKey: "SUPublicEDKey") as? String ?? ""
    }

    @Test func feedIsTheLatestReleasesAppcast() {
        #expect(Self.info["SUFeedURL"] as? String == "https://github.com/golobitch/fermata-mail/releases/latest/download/appcast.xml")
    }

    @Test func neverLooksOnItsOwn() {
        #expect(Self.info["SUEnableAutomaticChecks"] as? Bool == false)
        #expect(Self.info["SUAutomaticallyUpdate"] == nil)
        #expect(Self.info["SUEnableSystemProfiling"] == nil)
    }

    /// Sparkle doesn't even start until the person asks, and the button is ready before then.
    @Test func nothingRunsUntilAsked() {
        let updates = Updates()
        #expect(!updates.hasStarted)
        #expect(updates.canCheck)
    }

    /// The sandboxed app hands installing to Sparkle's installer, which it reaches by these names.
    @Test func sandboxCanReachSparklesInstaller() throws {
        #expect(Self.info["SUEnableInstallerLauncherService"] as? Bool == true)
        let task = try #require(SecTaskCreateFromSelf(nil))
        let names = SecTaskCopyValueForEntitlement(task, "com.apple.security.temporary-exception.mach-lookup.global-name" as CFString, nil)
        // Xcode adds names of its own to the test host, so these two need only be among them.
        let granted = Set(names as? [String] ?? [])
        #expect(granted.isSuperset(of: ["com.fermata-mail.Fermata-spks", "com.fermata-mail.Fermata-spki"]))
    }

    /// The owner adds the key once (docs/releasing.md); a release build refuses to run without it.
    @Test(.enabled(if: !publicKey.isEmpty, "SUPublicEDKey isn't set yet (docs/releasing.md)"))
    func updatesMustBeSignedWithTheOwnersKey() throws {
        #expect(Data(base64Encoded: Self.publicKey)?.count == 32)
        let updates = Updates()
        try updates.start()
        #expect(updates.canCheck)
    }
}
