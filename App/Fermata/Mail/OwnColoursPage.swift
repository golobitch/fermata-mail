import FermataScreens
import SwiftUI

/// An email kept in its own colours in dark (plan call 7; DarkOriginal.dc.html): on a light page
/// with corners of 10 pt, at most 640 pt wide, and under it the line that says why. An email the
/// person switched to its original colours has no line: the bar above it says so (DM6). Plain text
/// gives the page its own width: its column and the padding round it (DarkMain.dc.html). Off, its
/// content is drawn as it was before dark mode, at most 620 pt wide. The content keeps its place
/// either way, so switching between them keeps the web view, and the reading pane its scroll position.
struct OwnColoursPage<Content: View>: View {
    let isOn: Bool
    /// Whether the line goes under the page: the rule kept the email in its own colours.
    var saysWhy = true
    /// The page's greatest width while it is on.
    var width: CGFloat = 640
    @ViewBuilder let content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            content()
                .background(isOn ? Color(rgba: PaletteColour.content.light) : .clear)
                .clipShape(RoundedRectangle(cornerRadius: isOn ? 10 : 0))
            if isOn && saysWhy {
                Text(BodyDrawing.ownColoursLine)
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: isOn ? width : 620, alignment: .leading)
    }
}
