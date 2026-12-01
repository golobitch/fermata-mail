import SwiftUI

/// Placeholder until task 0.6: the header with Discard and Send.
struct ComposeWindow: View {
    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                Spacer()
                Text("New message").font(.system(size: 13, weight: .semibold))
                Spacer()
                LinkButton(link: .closeCompose) { Text("Discard").padding(.horizontal, 10) }
                LinkButton(link: .closeCompose) {
                    Text("Send").font(.system(size: 13, weight: .semibold)).foregroundStyle(.white)
                        .padding(.horizontal, 14).frame(height: 28)
                        .background(Theme.accent, in: RoundedRectangle(cornerRadius: 7))
                }
            }
            .padding(.horizontal, 16)
            .frame(height: Theme.headerHeight)
            .background(Theme.rail)
            Spacer()
        }
        .ignoresSafeArea()
        .frame(minWidth: 600, minHeight: 500)
    }
}
