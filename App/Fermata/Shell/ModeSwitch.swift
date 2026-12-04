import FermataScreens
import SwiftUI

/// The Mail/Calendar segment at the top of the sidebar.
struct ModeSwitch: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        HStack(spacing: 2) {
            segment("Mail", mode: .mail)
            segment("Calendar", mode: .calendar)
        }
        .padding(2)
        .background(Theme.segmentTrack, in: RoundedRectangle(cornerRadius: 8))
    }

    private func segment(_ title: String, mode: AppMode) -> some View {
        let isOn = model.navigator.screen.mode == mode
        return LinkButton(link: .mode(mode)) {
            Text(title)
                .font(.system(size: 13, weight: isOn ? .semibold : .regular))
                .foregroundStyle(Theme.text)
                .frame(maxWidth: .infinity, minHeight: 26)
                .background {
                    if isOn {
                        RoundedRectangle(cornerRadius: 6).fill(Theme.segmentPill).shadow(color: Theme.segmentShadow, radius: 1, y: 1)
                    }
                }
        }
    }
}
