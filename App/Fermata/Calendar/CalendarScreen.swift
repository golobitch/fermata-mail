import SwiftUI

/// Placeholder until task 0.5.
struct CalendarScreen: View {
    var body: some View { PlaceholderScreen(title: "Calendar") }
}

/// Placeholder until task 0.5: the mode switch, so Mail is reachable again.
struct CalendarSidebar: View {
    var body: some View {
        VStack(spacing: 0) {
            Color.clear.frame(height: Theme.headerHeight)
            ModeSwitch()
            Spacer()
        }
        .padding(.horizontal, 10)
    }
}
