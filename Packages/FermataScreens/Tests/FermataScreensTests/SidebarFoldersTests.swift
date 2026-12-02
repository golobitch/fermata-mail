import FermataCore
import Foundation
import Testing
@testable import FermataScreens

/// Folder rows under each account (owner's decision, 2026-12-01).
struct SidebarFoldersTests {
    static func mailbox(_ account: Account.ID, _ name: String, _ role: Mailbox.Role?) -> Mailbox {
        Mailbox(id: UUID(), accountID: account, name: name, role: role, providerID: name, unreadCount: 0)
    }

    @Test func foldersAreTheAccountsOtherMailboxesInOrder() {
        let account = UUID()
        let other = UUID()
        let mailboxes = [
            Self.mailbox(account, "INBOX", .inbox), Self.mailbox(account, "Sent Messages", .sent),
            Self.mailbox(account, "Drafts", .drafts), Self.mailbox(account, "Deleted Messages", .trash),
            Self.mailbox(account, "receipts", nil), Self.mailbox(account, "Junk", .junk),
            Self.mailbox(account, "Projects/Šola", nil), Self.mailbox(account, "Archive", .archive),
            Self.mailbox(other, "Archive", .archive),
        ]
        let names = SidebarFolders.folders(of: account, in: mailboxes).map(\.name)
        #expect(names == ["Archive", "Projects/Šola", "receipts", "Junk", "Deleted Messages"])
    }

    /// The fixture accounts have only Inbox, Drafts and Sent, so the phase 0 screens keep the mock's look.
    @Test func fixtureAccountsShowNoFolders() throws {
        let model = try fixtureModel()
        for account in model.accounts {
            #expect(SidebarFolders.folders(of: account.id, in: model.mailboxes).isEmpty)
        }
    }

    @Test func folderIcons() {
        let account = UUID()
        #expect(SidebarFolders.icon(for: Self.mailbox(account, "Archive", .archive)) == "archivebox")
        #expect(SidebarFolders.icon(for: Self.mailbox(account, "Junk", .junk)) == "xmark.bin")
        #expect(SidebarFolders.icon(for: Self.mailbox(account, "Deleted Messages", .trash)) == "trash")
        #expect(SidebarFolders.icon(for: Self.mailbox(account, "receipts", nil)) == "folder")
    }
}
