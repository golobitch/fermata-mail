import FermataScreens
import SwiftUI

/// The Today rail, 256 wide on the rail colour (Main.dc.html, aside).
struct TodayRail: View {
    let rail: TodayRailModel
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            PaneHeader {
                Text("Today").font(Theme.paneTitle)
                Spacer()
                Text(rail.dateLabel).font(.system(size: 12)).foregroundStyle(Theme.secondary)
            }
            .padding(.horizontal, 14)

            // Scrolls on a busy day; the header and "Open calendar" stay put.
            ScrollView {
                content
                    .padding(.horizontal, 14)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }

            LinkButton(link: .openCalendar) {
                Text("Open calendar")
                    .font(.system(size: 13, weight: .semibold))
                    .frame(maxWidth: .infinity, minHeight: 30)
                    .background(Theme.elevated, in: RoundedRectangle(cornerRadius: 8))
                    .overlay(RoundedRectangle(cornerRadius: 8).stroke(Theme.control))
            }
            .padding(.top, 12)
            .padding(.horizontal, 14)
        }
        .padding(.bottom, 14)
        .frame(width: Theme.railWidth)
        .frame(maxHeight: .infinity, alignment: .top)
        .background(Theme.rail)
    }

    /// Next up, the agenda and the dates found in mail: the part that scrolls.
    private var content: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let next = rail.nextUp {
                VStack(alignment: .leading, spacing: 1) {
                    Text(next.countdown).font(Theme.label).foregroundStyle(Theme.secondary)
                    Text(next.title).font(.system(size: 13, weight: .semibold))
                    Text(next.detail).font(.system(size: 12)).foregroundStyle(Theme.secondary)
                }
                .padding(.vertical, 9)
                .padding(.horizontal, 11)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Theme.elevated, in: RoundedRectangle(cornerRadius: 9))
                .overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(Theme.hairline))
            }
            VStack(alignment: .leading, spacing: 2) {
                ForEach(Array(rail.agenda.enumerated()), id: \.offset) { _, item in
                    HStack(alignment: .top, spacing: 9) {
                        Text(item.time)
                            .font(.system(size: 12).monospacedDigit())
                            .foregroundStyle(Theme.secondary)
                            .frame(width: 38, alignment: .leading)
                        RoundedRectangle(cornerRadius: 2).fill(Color(account: item.colorHex, in: Appearance(colorScheme))).frame(width: 3)
                        VStack(alignment: .leading, spacing: 0) {
                            Text(item.title).font(Theme.body)
                            Text(item.meta).font(Theme.label).foregroundStyle(Theme.secondary)
                        }
                    }
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.vertical, 6)
                    .padding(.horizontal, 2)
                }
            }
            .padding(.top, 14)

            Text("Found in your mail")
                .font(Theme.labelBold).foregroundStyle(Theme.secondary)
                .padding(.top, 18).padding(.bottom, 6)
            VStack(spacing: 6) {
                ForEach(rail.found) { item in
                    HStack(spacing: 8) {
                        VStack(alignment: .leading, spacing: 0) {
                            Text(item.title).font(Theme.body).lineLimit(1)
                            Text(item.meta).font(Theme.label).foregroundStyle(Theme.secondary).lineLimit(1)
                        }
                        Spacer(minLength: 0)
                        Button {} label: {
                            Text("Add")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(Theme.accentText)
                                .padding(.horizontal, 9)
                                .frame(height: 24)
                                .background(Theme.field, in: RoundedRectangle(cornerRadius: 6))
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Add \(item.title) to calendar")
                    }
                    .padding(.vertical, 8)
                    .padding(.horizontal, 10)
                    .background(Theme.elevated, in: RoundedRectangle(cornerRadius: 9))
                    .overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(Theme.dashed, style: StrokeStyle(lineWidth: 1, dash: [4, 3])))
                }
            }
        }
    }
}
