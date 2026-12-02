import AppKit
import Testing
@testable import Fermata

/// About Fermata (owner's decision, 2026-12-02; spec section 9).
struct AboutTests {
    @Test func versionLineShowsVersionAndBuild() {
        let info: [String: Any] = ["CFBundleShortVersionString": "0.0.3", "CFBundleVersion": "14"]
        #expect(AboutView.versionLine(info) == "Version 0.0.3 (14)")
    }

    /// The app menu starts with About Fermata, which opens this window rather than the standard
    /// panel, then Check for Updates.
    @Test func appMenuOpensAboutFermata() async throws {
        let appMenu = try #require(NSApp.mainMenu?.items.first?.submenu)
        #expect(appMenu.items.prefix(2).map(\.title) == ["About Fermata", "Check for Updates…"])
        appMenu.performActionForItem(at: 0)
        try await Task.sleep(for: .milliseconds(500))
        let window = NSApp.windows.first { $0.isVisible && $0.title == "About Fermata" }
        #expect(window != nil)
        window?.close()
    }

    /// Apache 2.0 asks for the licence, and any NOTICE, to travel with the binaries.
    /// `scripts/check.sh` checks the list against the packages the app links.
    @Test func acknowledgementsCarryEachPackagesLicence() throws {
        let packages = try Acknowledgement.bundled()
        let names = packages.map(\.name)
        #expect(Set(names).isSuperset(of: ["GRDB.swift", "Sparkle", "swift-nio", "swift-nio-imap", "swift-nio-ssl"]))
        #expect(names == names.sorted { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending })
        for package in packages {
            #expect(!package.license.isEmpty, "\(package.name) has no licence")
            #expect(package.url.host() == "github.com", "\(package.name): \(package.url)")
        }
        let nio = try #require(packages.first { $0.name == "swift-nio" })
        #expect(nio.license.contains("Apache License"))
        #expect(nio.notice?.contains("SwiftNIO") == true)
    }
}
