import FermataScreens
import SwiftUI

/// The bar above an email shown in its original colours (DarkMain.dc.html; spec section 13, "Show
/// original"): what is shown, and "Always for" its sender, or "Undo" once its sender's mail always
/// opens so. It takes the place of the line under an email the rule keeps in its own colours. At
/// most 664 pt wide, as in the mock; where its line would have less than 220 pt beside the button,
/// the button goes under the line, as the mock's wrapping row puts it.
struct OriginalColoursBar: View {
    @Environment(AppModel.self) private var model
    let pane: ReadingPaneModel

    var body: some View {
        if let line = pane.originalLine, let label = pane.alwaysLabel {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) {
                    text(line).frame(minWidth: 0, idealWidth: 220, maxWidth: .infinity, alignment: .leading)
                    button(label)
                }
                VStack(alignment: .leading, spacing: 8) {
                    text(line).frame(maxWidth: .infinity, alignment: .leading)
                    button(label)
                }
            }
            .padding(.vertical, 7)
            .padding(.leading, 12)
            .padding(.trailing, 8)
            .background(Theme.elevated, in: RoundedRectangle(cornerRadius: 8))
            .frame(maxWidth: 664, alignment: .leading)
        }
    }

    private func text(_ line: String) -> some View {
        Text(line)
            .font(.system(size: 12))
            .foregroundStyle(Theme.secondary)
            .fixedSize(horizontal: false, vertical: true)
    }

    private func button(_ label: String) -> some View {
        Button { pane.toggleAlways(in: model) } label: {
            Text(label)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(Theme.accentText)
                .padding(.horizontal, 9)
                .frame(height: 24)
                .background(Theme.field, in: RoundedRectangle(cornerRadius: 6))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .fixedSize()
    }
}
