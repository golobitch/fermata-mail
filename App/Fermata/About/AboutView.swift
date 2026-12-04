import AppKit
import SwiftUI

/// About Fermata (owner's decision, 2026-12-02; spec section 9): what Fermata is, its version,
/// Check for Updates, the project on GitHub, and the licences of the packages it's built with.
struct AboutView: View {
    @Environment(Updates.self) private var updates
    @State private var showsAcknowledgements = false

    static let projectURL = URL(string: "https://github.com/golobitch/fermata-mail")!

    /// "Version 0.0.3 (14)": the release, then its build number.
    static func versionLine(_ info: [String: Any]) -> String {
        let version = info["CFBundleShortVersionString"] as? String ?? "?"
        let build = info["CFBundleVersion"] as? String ?? "?"
        return "Version \(version) (\(build))"
    }

    var body: some View {
        VStack(spacing: 0) {
            Image(nsImage: NSApp.applicationIconImage)
                .resizable()
                .frame(width: 112, height: 112)
                .accessibilityHidden(true)
            Text("Fermata")
                .font(Theme.settingsTitle)
                .padding(.top, 6)
            Text(Self.versionLine(Bundle.main.infoDictionary ?? [:]))
                .font(.system(size: 12))
                .foregroundStyle(Theme.secondary)
                .textSelection(.enabled)
                .padding(.top, 2)

            VStack(alignment: .leading, spacing: 10) {
                Text("Mail and calendar for the Mac, sharing one window and one local store.")
                    .fontWeight(.semibold)
                Text("""
                    An invite is answered against your real day, and dates found in mail become \
                    suggested events. An unsubscribe is checked afterwards, and followed up if the \
                    sender keeps writing. AI assistants can read what you allow and queue changes, \
                    but nothing is sent until you click in Fermata.
                    """)
                Text("Your mail and events travel only between your providers and this Mac. There is no Fermata server.")
            }
            .font(Theme.body)
            .foregroundStyle(Theme.text)
            .lineSpacing(3)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.top, 18)

            HStack(spacing: 8) {
                AccentButton(title: "Check for Updates…") { updates.check() }
                    .disabled(!updates.canCheck)
                    .opacity(updates.canCheck ? 1 : 0.5)
                OutlineButton(title: "Acknowledgements") { showsAcknowledgements = true }
            }
            .padding(.top, 22)
            Link("github.com/golobitch/fermata-mail", destination: Self.projectURL)
                .font(.system(size: 12))
                .foregroundStyle(Theme.accentText)
                .padding(.top, 14)
        }
        .padding(.horizontal, 32)
        .padding(.top, 28)
        .padding(.bottom, 24)
        .frame(width: 440)
        .background(Theme.content)
        .sheet(isPresented: $showsAcknowledgements) { AcknowledgementsView() }
    }
}

/// The app menu's first items, in place of the standard About panel.
struct AppInfoCommands: View {
    @Environment(\.openWindow) private var openWindow
    let updates: Updates

    var body: some View {
        Button("About Fermata") { openWindow(id: WindowID.about) }
        Button("Check for Updates…") { updates.check() }
            .disabled(!updates.canCheck)
    }
}
