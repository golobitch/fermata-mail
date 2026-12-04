import FermataScreens
import SwiftUI

/// Column widths of the subscriptions table (Subscriptions.dc.html).
enum SubscriptionColumns {
    static let check: CGFloat = 16
    static let account: CGFloat = 96
    static let count: CGFloat = 64
    static let opened: CGFloat = 84
    static let how: CGFloat = 96
    static let status: CGFloat = 210
}

/// One sender row, at least 46 pt high.
struct SubscriptionRow: View {
    let row: SubscriptionRowItem
    let toggle: () -> Void
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        HStack(spacing: 12) {
            Toggle("Select \(row.name)", isOn: Binding(get: { row.isSelected }, set: { _ in toggle() }))
                .labelsHidden()
                .toggleStyle(.checkbox)
                .disabled(row.isLocked)
                .frame(width: SubscriptionColumns.check)
            VStack(alignment: .leading, spacing: 0) {
                Text(row.name).font(.system(size: 13, weight: .semibold)).lineLimit(1)
                Text(row.secondary).font(Theme.label).foregroundStyle(Theme.secondary).lineLimit(1)
            }
            .frame(minWidth: 200, maxWidth: .infinity, alignment: .leading)
            HStack(spacing: 5) {
                RoundedRectangle(cornerRadius: 2).fill(Color(account: row.accountColorHex, in: Appearance(colorScheme))).frame(width: 8, height: 8)
                Text(row.accountLabel).font(.system(size: 12)).lineLimit(1)
            }
            .frame(width: SubscriptionColumns.account, alignment: .leading)
            Text("\(row.count)").font(Theme.body.monospacedDigit()).frame(width: SubscriptionColumns.count, alignment: .trailing)
            Text(row.openedLabel).font(.system(size: 12)).foregroundStyle(Theme.secondary)
                .frame(width: SubscriptionColumns.opened, alignment: .leading)
            Text(row.howLabel).font(.system(size: 12)).frame(width: SubscriptionColumns.how, alignment: .leading)
            StatusChip(text: row.statusLabel, tone: row.tone)
                .frame(width: SubscriptionColumns.status, alignment: .leading)
        }
        .padding(.horizontal, 14)
        .frame(minHeight: 46)
        .background(row.isSelected ? Theme.panel : .clear)
    }
}

/// A 22 pt status chip in one of four tones.
struct StatusChip: View {
    let text: String
    let tone: ChipTone

    var body: some View {
        let colours: (Color, Color) =
            switch tone {
            case .neutral: (Theme.field, Theme.text)
            case .watch: (Theme.warningBackground, Theme.warningText)
            case .good: (Theme.goodBackground, Theme.goodText)
            case .bad: (Theme.badBackground, Theme.badText)
            }
        Text(text)
            .font(Theme.labelBold)
            .foregroundStyle(colours.1)
            .lineLimit(1)
            .padding(.horizontal, 9)
            .frame(height: 22)
            .background(colours.0, in: Capsule())
    }
}
