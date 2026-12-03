import SwiftUI

/// The send banner's look (ComposeSettings.dc.html, spec section 14): a clock, what is being sent
/// and three actions. A value view: Settings draws one as a sample with no actions, and the live
/// banner passes the real ones. A missing action leaves its button drawn and doing nothing.
struct SendBannerPill: View {
    let clock: String
    let about: String
    var undo: (() -> Void)?
    var edit: (() -> Void)?
    var sendNow: (() -> Void)?

    var body: some View {
        HStack(spacing: 6) {
            Text("Sending in \(clock)")
                .font(.system(size: 13, weight: .semibold).monospacedDigit())
            Text(about)
                .foregroundStyle(Theme.secondary)
                .padding(.trailing, 10)
            Button("Undo") { undo?() }.buttonStyle(QuietPillButton())
            Button("Edit") { edit?() }.buttonStyle(QuietPillButton())
            Button("Send now") { sendNow?() }.buttonStyle(FilledPillButton())
        }
        .font(Theme.body)
        .lineLimit(1)
        .fixedSize()
        .padding(.leading, 18)
        .padding(.trailing, 8)
        .frame(height: 42)
        .background(Theme.content, in: Capsule())
        // The 1 pt border is a filled capsule behind, so the pill is 44 high in all. A stroked
        // capsule left a stray vertical stroke at each end when snapshotted.
        .padding(1)
        .background(Theme.control, in: Capsule())
    }
}

/// Undo and Edit: 28 high, a `control` border on white.
private struct QuietPillButton: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .padding(.horizontal, 12)
            .frame(height: 28)
            .background(Theme.content, in: RoundedRectangle(cornerRadius: 7))
            .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(Theme.control))
            .opacity(configuration.isPressed ? 0.7 : 1)
    }
}

/// Send now: filled accent with white semibold text.
private struct FilledPillButton: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(.white)
            .padding(.horizontal, 14)
            .frame(height: 28)
            .background(Theme.accent, in: RoundedRectangle(cornerRadius: 7))
            .opacity(configuration.isPressed ? 0.7 : 1)
    }
}
