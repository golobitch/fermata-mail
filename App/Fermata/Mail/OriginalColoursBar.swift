import FermataScreens
import SwiftUI

/// The bar above an email shown in its original colours (DarkMain.dc.html; spec section 13, "Show
/// original"): what is shown, and "Always for" its sender, or "Undo" once its sender's mail always
/// opens so. It takes the place of the line under an email the rule keeps in its own colours. As
/// wide as the light page under it.
struct OriginalColoursBar: View {
    @Environment(AppModel.self) private var model
    let pane: ReadingPaneModel

    var body: some View {
        if let line = pane.originalLine, let label = pane.alwaysLabel {
            HStack(spacing: 8) {
                Text(line)
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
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
            }
            .padding(.vertical, 7)
            .padding(.leading, 12)
            .padding(.trailing, 8)
            .background(Theme.elevated, in: RoundedRectangle(cornerRadius: 8))
            .frame(maxWidth: 640, alignment: .leading)
        }
    }
}
