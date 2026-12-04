import FermataScreens
import SwiftUI

/// The Summaries pane (spec section 15, "Language"): the language summaries are written in, from
/// "Same as the thread", the default, then each language the model on this Mac handles. It has no
/// mock, so it takes ComposeSettings.dc.html's measures. The choice is saved at once.
struct SummariesSettings: View {
    @Environment(AppModel.self) private var model

    static let note = "“Same as the thread” writes each summary in the thread’s language. A thread in a language the "
        + "model can’t read is not summarised, whatever is chosen here."

    var body: some View {
        @Bindable var setting = model.summaryLanguage
        VStack(alignment: .leading, spacing: 18) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Summaries").font(Theme.settingsTitle)
                Text("Written by the model on this Mac, only when you ask.").font(Theme.body).foregroundStyle(Theme.secondary)
            }
            VStack(alignment: .leading, spacing: 10) {
                Text("Language").font(Theme.labelBold).foregroundStyle(Theme.secondary)
                Picker("Language", selection: $setting.chosen) {
                    ForEach(setting.choices) { choice in
                        Text(verbatim: choice.title).tag(choice)
                    }
                }
                .labelsHidden()
                .fixedSize()
                Text(Self.note)
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.secondary)
                    .frame(maxWidth: 620, alignment: .leading)
            }
        }
        .padding(.vertical, 22)
        .padding(.horizontal, 28)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}
