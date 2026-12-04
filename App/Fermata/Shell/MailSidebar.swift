import FermataCore
import FermataScreens
import SwiftUI

/// The Mail-mode sidebar (Main.dc.html, nav), shared by every Mail-mode screen.
struct MailSidebar: View {
    @Environment(AppModel.self) private var model
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let counts = SidebarCounts(model: model)
        let screen = model.navigator.screen
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 0) {
                Color.clear.frame(height: Theme.headerHeight)
                ModeSwitch()
                LinkButton(link: .newMessage) {
                    Label("New message", systemImage: "square.and.pencil")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(Theme.onAccent)
                        .frame(maxWidth: .infinity, minHeight: 32)
                        .background(Theme.accent, in: RoundedRectangle(cornerRadius: 8))
                }
                .padding(.top, 12)
            }
            .padding(.horizontal, 10)

            // Scrolls once accounts outgrow the window; the top and the footer stay put.
            ScrollView {
                mailboxes(counts, screen)
                    .padding(.horizontal, 10)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.bottom, 16)

            VStack(alignment: .leading, spacing: 0) {
                LinkButton(link: .addAccount) {
                    SidebarRow(title: "Add account", systemImage: "plus", iconColor: Theme.secondary, isSelected: false) {}
                }
                Text(counts.syncFooter)
                    .font(Theme.label)
                    .foregroundStyle(Theme.secondary)
                    .padding(.horizontal, 8)
                    .padding(.top, 8)
            }
            .padding(.horizontal, 10)
        }
        .padding(.bottom, 12)
    }

    /// Favourites, agents, accounts and smart mailboxes: the part that scrolls.
    private func mailboxes(_ counts: SidebarCounts, _ screen: Screen) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            SidebarHeader("Favourites")
            favourite("All Inboxes", "tray", .allInboxes, count: counts.allInboxesUnread)
            favourite("Today", "calendar", .today, count: counts.today)
            favourite("Flagged", "flag", .flagged, count: counts.flagged)
            favourite("Snoozed", "clock", .snoozed, count: 0)
            favourite("Drafts", "doc", .drafts, count: counts.drafts)
            // Spec section 14: under Drafts, only while it holds something. It opens at its first row.
            if counts.outbox > 0 {
                Button { SendActions(model: model).openOutbox() } label: {
                    SidebarRow(title: "Outbox", systemImage: "tray.and.arrow.up", iconColor: Theme.accentText, isSelected: screen == .mail(.outbox)) {
                        SidebarCount(counts.outbox)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            favourite("Sent", "paperplane", .sent, count: 0)

            SidebarHeader("Agents")
            LinkButton(link: .needsApproval) {
                SidebarRow(
                    title: "Needs approval", systemImage: "checkmark.shield", iconColor: Theme.accentText,
                    isSelected: screen == .approvals
                ) {
                    if counts.needsApproval > 0 {
                        Text("\(counts.needsApproval)")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundStyle(Theme.onAccent)
                            .frame(minWidth: 18, minHeight: 18)
                            .background(Theme.accent, in: Capsule())
                    }
                }
            }

            SidebarHeader("Accounts")
            ForEach(model.accounts) { account in
                accountRow(account, unread: counts.unreadByAccount[account.id] ?? 0, isSelected: screen == .mail(.account(account.id)))
                ForEach(SidebarFolders.folders(of: account.id, in: model.mailboxes)) { folder in
                    folderRow(folder, isSelected: screen == .mail(.folder(folder.id)))
                }
            }

            SidebarHeader("Smart mailboxes")
            LinkButton(link: .subscriptions) {
                SidebarRow(
                    title: "Subscriptions", systemImage: "envelope.badge", iconColor: Theme.secondary,
                    isSelected: screen == .subscriptions
                ) {
                    SidebarCount(counts.subscriptions)
                }
            }
        }
    }

    private func favourite(_ title: String, _ icon: String, _ selection: MailboxSelection, count: Int) -> some View {
        LinkButton(link: .mailbox(selection)) {
            SidebarRow(title: title, systemImage: icon, iconColor: Theme.accentText, isSelected: model.navigator.screen == .mail(selection)) {
                SidebarCount(count)
            }
        }
    }

    /// Indented under its account, so the icon lines up with the account's name.
    private func folderRow(_ folder: Mailbox, isSelected: Bool) -> some View {
        LinkButton(link: .mailbox(.folder(folder.id))) {
            SidebarRow(title: folder.name, systemImage: SidebarFolders.icon(for: folder), iconColor: Theme.secondary, isSelected: isSelected) {
                SidebarCount(folder.unreadCount)
            }
            .padding(.leading, 11)
        }
    }

    private func accountRow(_ account: Account, unread: Int, isSelected: Bool) -> some View {
        LinkButton(link: .mailbox(.account(account.id))) {
            HStack(spacing: 9) {
                RoundedRectangle(cornerRadius: 3).fill(Color(account: account.colorHex, in: Appearance(colorScheme))).frame(width: 10, height: 10)
                VStack(alignment: .leading, spacing: 0) {
                    Text(account.displayName).font(Theme.body).foregroundStyle(Theme.text)
                    Text(account.provider == .standards ? "\(account.serviceName) · IMAP" : account.serviceName)
                        .font(Theme.label).foregroundStyle(Theme.secondary)
                }
                Spacer(minLength: 0)
                SidebarCount(unread)
            }
            .padding(.leading, 11)
            .padding(.trailing, 8)
            .frame(height: Theme.accountRowHeight)
            .background(isSelected ? Theme.selectedRow : .clear, in: RoundedRectangle(cornerRadius: 6))
        }
    }
}

/// "Favourites", "Agents" and the other sidebar section titles.
struct SidebarHeader: View {
    let title: String
    init(_ title: String) { self.title = title }

    var body: some View {
        Text(title)
            .font(Theme.labelBold)
            .foregroundStyle(Theme.secondary)
            .padding(.horizontal, 8)
            .padding(.top, 18)
            .padding(.bottom, 4)
    }
}

/// A 28 pt sidebar row with an icon, a title and trailing content.
struct SidebarRow<Trailing: View>: View {
    let title: String
    let systemImage: String
    let iconColor: Color
    let isSelected: Bool
    @ViewBuilder let trailing: () -> Trailing

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: systemImage)
                .font(.system(size: 13))
                .foregroundStyle(iconColor)
                .frame(width: 16)
            Text(title)
                .font(.system(size: 13, weight: isSelected ? .semibold : .regular))
                .foregroundStyle(Theme.text)
            Spacer(minLength: 0)
            trailing()
        }
        .padding(.horizontal, 8)
        .frame(height: Theme.sidebarRowHeight)
        .background(isSelected ? Theme.selectedRow : .clear, in: RoundedRectangle(cornerRadius: 6))
    }
}

/// A sidebar count; empty when zero, as in the mock.
struct SidebarCount: View {
    let value: Int
    init(_ value: Int) { self.value = value }

    var body: some View {
        if value > 0 {
            Text("\(value)").font(.system(size: 12)).foregroundStyle(Theme.secondary)
        }
    }
}
