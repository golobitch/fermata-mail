import SwiftUI

/// The send banner's look (ComposeSettings.dc.html, spec section 14): a clock, what is being sent
/// and three actions. A value view: Settings draws one as a sample with no actions, and the live
/// banner passes the real ones. A missing action leaves its button drawn and doing nothing.
struct SendBannerPill: View {
    let clock: String
    let about: String
    /// "1 more waiting", when another send waits. It opens the Outbox (R15).
    var moreWaiting: String?
    var openOutbox: (() -> Void)?
    var undo: (() -> Void)?
    var edit: (() -> Void)?
    var sendNow: (() -> Void)?

    var body: some View {
        HStack(spacing: 6) {
            HStack(spacing: 6) {
                Text("Sending in \(clock)")
                    .font(.system(size: 13, weight: .semibold).monospacedDigit())
                    .fixedSize()
                // Only the subject and recipient give way to a narrow window: they truncate,
                // and the clock, the count and the buttons stay on screen.
                Text(about)
                    .foregroundStyle(Theme.secondary)
                    .layoutPriority(-1)
                if let moreWaiting {
                    HStack(spacing: 6) {
                        Text("·")
                        Button(moreWaiting) { openOutbox?() }
                            .buttonStyle(.plain)
                            .accessibilityHint("Opens the Outbox")
                    }
                    .foregroundStyle(Theme.secondary)
                    .fixedSize()
                }
            }
            .padding(.trailing, 10)
            // Undo Send (⌘Z) is the live banner's Undo; the sample takes no keys.
            Button("Undo") { undo?() }
                .buttonStyle(QuietPillButton())
                .keyboardShortcut(undo == nil ? nil : KeyboardMap.menuShortcut("Undo Send"))
            Button("Edit") { edit?() }.buttonStyle(QuietPillButton())
            Button("Send now") { sendNow?() }.buttonStyle(FilledPillButton())
        }
        .modifier(SendCapsule(trailing: 8))
    }
}

/// The banner's capsule (MainSending.dc.html): 44 high, `elevated`, with a 1 pt `control` border and
/// 18 before its text. The line after an action and the reopen and wake notice use it too. It
/// hugs its content, and a text in it truncates when the width offered is less. The border is a
/// filled capsule behind, because a stroked capsule left a stray vertical stroke at each end when
/// snapshotted.
struct SendCapsule: ViewModifier {
    /// After the last text or button: 18 after text, 8 after a button.
    var trailing: CGFloat = 18

    func body(content: Content) -> some View {
        content
            .font(Theme.body)
            .lineLimit(1)
            .padding(.leading, 18)
            .padding(.trailing, trailing)
            .frame(height: 42)
            .background(Theme.elevated, in: Capsule())
            .padding(1)
            .background(Theme.control, in: Capsule())
    }
}

/// Undo and Edit: 28 high, a `control` border on `elevated`. The Outbox's pane uses it too.
struct QuietPillButton: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .fixedSize()
            .padding(.horizontal, 12)
            .frame(height: 28)
            .background(Theme.elevated, in: RoundedRectangle(cornerRadius: 7))
            .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(Theme.control))
            .opacity(configuration.isPressed ? 0.7 : 1)
    }
}

/// Send now: filled `accent` with `onAccent` semibold text. The Outbox's pane uses it too.
struct FilledPillButton: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .fixedSize()
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(Theme.onAccent)
            .padding(.horizontal, 14)
            .frame(height: 28)
            .background(Theme.accent, in: RoundedRectangle(cornerRadius: 7))
            .opacity(configuration.isPressed ? 0.7 : 1)
    }
}
