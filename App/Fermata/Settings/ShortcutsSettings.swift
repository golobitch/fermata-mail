import SwiftUI

/// Settings › Shortcuts: the whole keyboard map, so it is documented in one place (task 2.6).
struct ShortcutsSettings: View {
    static var rows: [KeyboardMap.Entry] { KeyboardMap.entries }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Text("Shortcuts").font(Theme.paneTitle)
                Text("Every action in Mail and Compose has a key. They follow Apple Mail's.")
                    .font(Theme.body).foregroundStyle(Theme.secondary)
                VStack(spacing: 0) {
                    ForEach(Array(Self.rows.enumerated()), id: \.element.id) { index, entry in
                        if index > 0 { Rectangle().fill(Theme.hairline).frame(height: 1) }
                        HStack(spacing: 8) {
                            Text(entry.action).font(Theme.body)
                            if let note = entry.note {
                                Text(note).font(Theme.label).foregroundStyle(Theme.secondary)
                            }
                            Spacer()
                            Text(entry.display).font(.system(size: 13, design: .rounded)).foregroundStyle(Theme.secondary)
                        }
                        .padding(.horizontal, 14)
                        .frame(height: 32)
                    }
                }
                .overlay(RoundedRectangle(cornerRadius: 10).stroke(Theme.hairline))
            }
            .padding(28)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}
