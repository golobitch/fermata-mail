import SwiftUI

/// Placeholder until task 0.4.
struct MailScreen: View {
    var body: some View { PlaceholderScreen(title: "Mail") }
}

/// A screen that only shows its name; tasks 0.4 to 0.8 replace each one.
struct PlaceholderScreen: View {
    let title: String

    var body: some View {
        VStack(spacing: 0) {
            PaneHeader { Text(title).font(Theme.paneTitle) }
                .padding(.horizontal, 18)
            Rectangle().fill(Theme.hairline).frame(height: 1)
            Spacer()
        }
    }
}
