import FermataScreens
import SwiftUI

/// An email kept in its own colours in dark (plan call 7; DarkOriginal.dc.html): on a light page
/// with corners of 10 pt, at most 640 pt wide, and under it the line that says why. Off, its content
/// is drawn as it was before dark mode, at most 620 pt wide. The content keeps its place either
/// way, so switching between them keeps the web view, and the reading pane its scroll position.
struct OwnColoursPage<Content: View>: View {
    let isOn: Bool
    @ViewBuilder let content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            content()
                .background(isOn ? Color(rgba: PaletteColour.content.light) : .clear)
                .clipShape(RoundedRectangle(cornerRadius: isOn ? 10 : 0))
            if isOn {
                Text(BodyDrawing.ownColoursLine)
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: isOn ? 640 : 620, alignment: .leading)
    }
}
