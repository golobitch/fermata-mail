import FermataCore
import FermataScreens
import SwiftUI

/// "What a sweep does" (Subscriptions.dc.html, aside).
struct SweepRail: View {
    let sweep: SweepModel

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("What a sweep does").font(Theme.paneTitle).frame(height: 36, alignment: .bottom)
            VStack(alignment: .leading, spacing: 10) {
                step(1, "Asks the sender, their way", "Uses the unsubscribe address each sender puts in the mail header. One request, or one email from the right account.")
                step(2, "Watches for \(Policy.unsubscribeWatchDays) days", "Senders get time to process it. You see nothing unless something goes wrong.")
                step(3, "Makes it stick", "Still mailing after that? Their mail skips the inbox, and you are offered a block.")
            }
            if let last = sweep.lastSweep {
                VStack(alignment: .leading, spacing: 6) {
                    Text(last.title).font(Theme.labelBold).foregroundStyle(Theme.secondary)
                    LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)], spacing: 8) {
                        tile(last.asked, "asked")
                        tile(last.quiet, "quiet since")
                        tile(last.watching, "being watched")
                        tile(last.stillMailing, "still mailing")
                    }
                }
            }
            WarningNote(text: "Senders that fail authentication are never contacted. Asking a spammer to unsubscribe only confirms your address, so those can only be blocked.")
            Spacer(minLength: 0)
            Text("Senders without a one-click or email unsubscribe are listed but not automated. Open their page yourself, or skip the inbox for them.")
                .font(Theme.label)
                .foregroundStyle(Theme.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, 16)
        .padding(.bottom, 16)
        .frame(width: 280)
        .frame(maxHeight: .infinity, alignment: .top)
        .background(Theme.rail)
    }

    private func step(_ number: Int, _ title: String, _ detail: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Text("\(number)")
                .font(.system(size: 12, weight: .bold))
                .foregroundStyle(Theme.onAccent)
                .frame(width: 22, height: 22)
                .background(Theme.accent, in: Circle())
            VStack(alignment: .leading, spacing: 0) {
                Text(title).font(.system(size: 13, weight: .semibold))
                Text(detail).font(.system(size: 12)).foregroundStyle(Theme.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func tile(_ value: Int, _ label: String) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("\(value)").font(.system(size: 17, weight: .bold))
            Text(label).font(Theme.label).foregroundStyle(Theme.secondary)
        }
        .padding(.vertical, 8)
        .padding(.horizontal, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.elevated, in: RoundedRectangle(cornerRadius: 9))
        .overlay(RoundedRectangle(cornerRadius: 9).stroke(Theme.hairline))
    }
}
