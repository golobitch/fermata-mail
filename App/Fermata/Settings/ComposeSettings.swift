import FermataScreens
import SwiftUI

/// The Compose pane (ComposeSettings.dc.html): the send delay, chosen from five segments. The
/// choice is saved at once (spec section 14).
struct ComposeSettings: View {
    @Environment(AppModel.self) private var model

    /// The five segments, in order.
    static let segmentTitles = SendDelay.allCases.map(\.title)

    /// The delay as the segments read and write it: the saved preference.
    static func delayBinding(_ model: AppModel) -> Binding<SendDelay> {
        Binding(get: { model.preferences.sendDelay }, set: { model.preferences.sendDelay = $0 })
    }

    /// The sample banner's clock for a delay.
    static func sampleClock(_ delay: SendDelay) -> String {
        SendDesk.clock(TimeInterval(delay.rawValue))
    }

    var body: some View {
        let delay = model.preferences.sendDelay
        VStack(alignment: .leading, spacing: 18) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Compose").font(Theme.settingsTitle)
                Text("What happens when you click Send.").font(Theme.body).foregroundStyle(Theme.secondary)
            }
            VStack(alignment: .leading, spacing: 10) {
                Text("Send delay").font(Theme.labelBold).foregroundStyle(Theme.secondary)
                SendDelaySegments(selection: Self.delayBinding(model))
                Text(delay.settingsLine).frame(maxWidth: 620, alignment: .leading)
                VStack(alignment: .leading, spacing: 4) {
                    Text("If you quit while a message is waiting, Fermata asks whether to send it first.")
                    Text("If the Mac goes to sleep first, the message is sent when it wakes, and Fermata tells you.")
                }
                .font(.system(size: 12))
                .foregroundStyle(Theme.secondary)
                .frame(maxWidth: 620, alignment: .leading)
            }
            if delay != .off {
                VStack(alignment: .leading, spacing: 10) {
                    Text("After you click Send").font(Theme.labelBold).foregroundStyle(Theme.secondary)
                    SendBannerPill(clock: Self.sampleClock(delay), about: "Re: Q1 roadmap review, to Ana Novak")
                        .accessibilityHidden(true)
                    Text("Undo puts the message back in Drafts. Edit opens it again as you left it. The message is also in the Outbox until it goes.")
                        .font(.system(size: 12))
                        .foregroundStyle(Theme.secondary)
                        .frame(maxWidth: 620, alignment: .leading)
                }
            }
        }
        .padding(.vertical, 22)
        .padding(.horizontal, 28)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

/// Five equal segments on a `segmentTrack`, the chosen one a `segmentPill`.
private struct SendDelaySegments: View {
    @Binding var selection: SendDelay

    var body: some View {
        HStack(spacing: 2) {
            ForEach(SendDelay.allCases, id: \.self) { delay in
                let isChosen = delay == selection
                Button { selection = delay } label: {
                    Text(delay.title)
                        .font(.system(size: 13, weight: isChosen ? .semibold : .regular))
                        .frame(minWidth: 104 - 24)
                        .padding(.horizontal, 12)
                        .frame(height: 28)
                        .background(isChosen ? Theme.segmentPill : .clear, in: RoundedRectangle(cornerRadius: 7))
                        .contentShape(RoundedRectangle(cornerRadius: 7))
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(isChosen ? [.isButton, .isSelected] : .isButton)
            }
        }
        .fixedSize()
        .padding(2)
        .background(Theme.segmentTrack, in: RoundedRectangle(cornerRadius: 9))
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Send delay")
    }
}
