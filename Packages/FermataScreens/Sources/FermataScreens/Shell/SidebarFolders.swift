import FermataCore
import Foundation

/// The folder rows under each account in the Mail sidebar (spec section 6): every mailbox but
/// Inbox, Drafts and Sent, which the favourites already show.
public nonisolated enum SidebarFolders {
    /// Archive, then the person's own folders A to Z, then Junk and Trash.
    public static func folders(of account: Account.ID, in mailboxes: [Mailbox]) -> [Mailbox] {
        mailboxes
            .filter { $0.accountID == account && $0.role != .inbox && $0.role != .drafts && $0.role != .sent }
            .sorted { lhs, rhs in
                let (left, right) = (rank(lhs), rank(rhs))
                if left != right { return left < right }
                return lhs.name.localizedStandardCompare(rhs.name) == .orderedAscending
            }
    }

    public static func icon(for mailbox: Mailbox) -> String {
        switch mailbox.role {
        case .archive: "archivebox"
        case .junk: "xmark.bin"
        case .trash: "trash"
        default: "folder"
        }
    }

    private static func rank(_ mailbox: Mailbox) -> Int {
        switch mailbox.role {
        case .archive: 0
        case .junk: 2
        case .trash: 3
        default: 1
        }
    }
}
