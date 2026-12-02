import FermataCore
import FermataScreens
import SwiftUI

/// The Subscriptions screen: every list sender, a sweep, and how it works (Subscriptions.dc.html).
struct SubscriptionsScreen: View {
    @Environment(AppModel.self) private var model
    @State private var sweep: SweepModel?

    var body: some View {
        HStack(spacing: 0) {
            if let sweep {
                content(sweep).frame(minWidth: 560, maxWidth: .infinity)
                Rectangle().fill(Theme.hairline).frame(width: 1)
                SweepRail(sweep: sweep)
            }
        }
        .onAppear { if sweep == nil { sweep = SweepModel(model: model) } }
    }

    private func content(_ sweep: SweepModel) -> some View {
        @Bindable var sweep = sweep
        let rows = sweep.rows
        return VStack(spacing: 0) {
            HStack(alignment: .center, spacing: 24) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Subscriptions").font(Theme.settingsTitle)
                    Text("Everyone who mails you on a list, across all accounts. Pick who goes.")
                        .font(Theme.body).foregroundStyle(Theme.secondary)
                }
                Spacer(minLength: 0)
                HStack(spacing: 22) {
                    stat(sweep.stats.senders, "senders")
                    stat(sweep.stats.mails, "mails in 30 days")
                    stat(sweep.stats.neverOpened, "never opened")
                }
            }
            .padding(.top, 14)
            .padding(.horizontal, 24)
            .padding(.bottom, 12)

            HStack(spacing: 6) {
                ForEach(SweepFilter.allCases, id: \.self) { option in
                    FilterChip(title: option.title, isOn: sweep.filter == option) { sweep.filter = option }
                }
                Spacer()
            }
            .padding(.horizontal, 24)
            .padding(.bottom, 12)

            ScrollView([.vertical, .horizontal]) {
                VStack(alignment: .leading, spacing: 0) {
                    VStack(spacing: 0) {
                        header
                        ForEach(rows) { row in
                            Rectangle().fill(Theme.sidebar).frame(height: 1)
                            SubscriptionRow(row: row) { sweep.toggle(row.id) }
                        }
                    }
                    .frame(minWidth: 760)
                    .overlay(RoundedRectangle(cornerRadius: 10).stroke(Theme.hairline))
                    Text("Showing \(rows.count) of \(sweep.stats.senders)")
                        .font(Theme.label).foregroundStyle(Theme.secondary)
                        .padding(.vertical, 8).padding(.horizontal, 2)
                }
                .padding(.horizontal, 24)
            }

            footer(sweep)
        }
    }

    private var header: some View {
        HStack(spacing: 12) {
            Color.clear.frame(width: SubscriptionColumns.check, height: 1)
            Text("Sender").frame(minWidth: 200, maxWidth: .infinity, alignment: .leading)
            Text("Account").frame(width: SubscriptionColumns.account, alignment: .leading)
            Text("30 days").frame(width: SubscriptionColumns.count, alignment: .trailing)
            Text("Opened").frame(width: SubscriptionColumns.opened, alignment: .leading)
            Text("How").frame(width: SubscriptionColumns.how, alignment: .leading)
            Text("Status").frame(width: SubscriptionColumns.status, alignment: .leading)
        }
        .font(Theme.labelBold)
        .foregroundStyle(Theme.secondary)
        .padding(.horizontal, 14)
        .frame(height: 32)
    }

    private func footer(_ sweep: SweepModel) -> some View {
        @Bindable var sweep = sweep
        return HStack(spacing: 14) {
            if sweep.hasRun {
                Image(systemName: "checkmark").font(.system(size: 14, weight: .bold)).foregroundStyle(Theme.goodText)
                Text(sweep.doneLabel).font(.system(size: 13, weight: .semibold))
                Spacer()
                OutlineButton(title: "Show before") { sweep.showBefore() }
            } else {
                AccentButton(title: sweep.actionLabel, height: 34) { sweep.run() }
                    .disabled(!sweep.canRun)
                    .opacity(sweep.canRun ? 1 : 0.5)
                Toggle("Also archive what they already sent", isOn: $sweep.alsoArchive).toggleStyle(.checkbox)
                Spacer()
                Text("Takes a few seconds. No web pages are opened.").font(Theme.label).foregroundStyle(Theme.secondary)
            }
        }
        .padding(.vertical, 12)
        .padding(.horizontal, 24)
        .frame(minHeight: 58)
        .background(Theme.panel)
        .overlay(alignment: .top) { Rectangle().fill(Theme.hairline).frame(height: 1) }
    }

    private func stat(_ value: Int, _ label: String) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("\(value)").font(.system(size: 20, weight: .bold))
            Text(label).font(Theme.label).foregroundStyle(Theme.secondary)
        }
    }
}
