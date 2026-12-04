import FermataScreens
import SwiftUI

/// The queue column (Approvals.dc.html, section): what agents queued, newest first.
struct ApprovalQueueList: View {
    @Bindable var approvals: ApprovalsModel

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            PaneHeader {
                VStack(alignment: .leading, spacing: 0) {
                    Text("Needs approval").font(Theme.paneTitle)
                    Text("Queued by agents. Nothing here has left your Mac.").font(Theme.label).foregroundStyle(Theme.secondary)
                }
            }
            .padding(.leading, 18)
            .padding(.trailing, 14)

            VStack(spacing: 2) {
                ForEach(approvals.items) { item in
                    row(item, isSelected: approvals.selectedID == item.id)
                }
            }
            .padding(.horizontal, 8)
            .padding(.top, 4)

            Spacer(minLength: 12)
            Text("Agents can search and read without asking, in the accounts you allowed. Anything that changes mail or calendars waits here.")
                .font(.system(size: 12))
                .foregroundStyle(Theme.toolbarIcon)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.vertical, 10)
                .padding(.horizontal, 12)
                .background(Theme.rail, in: RoundedRectangle(cornerRadius: 9))
                .padding(.horizontal, 8)
                .padding(.bottom, 12)
        }
    }

    private func row(_ item: ApprovalItem, isSelected: Bool) -> some View {
        let primary: Color = isSelected ? Theme.onAccent : Theme.text
        let secondary: Color = isSelected ? Theme.onAccent : Theme.secondary
        return Button { approvals.selectedID = item.id } label: {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: item.systemImage).font(.system(size: 15)).frame(width: 18).padding(.top, 1)
                VStack(alignment: .leading, spacing: 2) {
                    HStack(alignment: .firstTextBaseline) {
                        Text(item.kindLabel).font(.system(size: 13, weight: .bold))
                        Spacer(minLength: 8)
                        Text(item.timeLabel).font(Theme.label).foregroundStyle(secondary)
                    }
                    Text(item.title).font(Theme.body).lineLimit(1)
                    Text(item.detail).font(Theme.body).foregroundStyle(secondary).lineLimit(1)
                    HStack(spacing: 6) {
                        chip(item.agentName, bold: true, isSelected: isSelected)
                        chip(item.accountLabel, bold: false, isSelected: isSelected)
                    }
                    .padding(.top, 3)
                }
            }
            .foregroundStyle(primary)
            .padding(.vertical, 10)
            .padding(.horizontal, 10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(isSelected ? Theme.accent : .clear, in: RoundedRectangle(cornerRadius: 8))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func chip(_ text: String, bold: Bool, isSelected: Bool) -> some View {
        Text(text)
            .font(.system(size: 11, weight: bold ? .semibold : .regular))
            .foregroundStyle(Theme.text)
            .padding(.horizontal, 7)
            .frame(height: 20)
            .background(isSelected ? Theme.chipOnSelection : Theme.field, in: RoundedRectangle(cornerRadius: 5))
    }
}
