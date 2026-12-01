import FermataCore
import Foundation

/// The numbers in the Mail sidebar, computed from the models.
struct SidebarCounts: Equatable {
    let allInboxesUnread: Int
    let today: Int
    let flagged: Int
    let drafts: Int
    let unreadByAccount: [Account.ID: Int]
    let subscriptions: Int
    let needsApproval: Int
    let syncFooter: String

    init(model: AppModel) {
        let inboxes = model.mailboxes.filter { $0.role == .inbox }
        let inboxIDs = Set(inboxes.map(\.id))
        let draftIDs = model.mailboxIDs(role: .drafts)
        let inInbox = model.messages.filter { !inboxIDs.isDisjoint(with: $0.mailboxIDs) }

        allInboxesUnread = inboxes.reduce(0) { $0 + $1.unreadCount }
        unreadByAccount = inboxes.reduce(into: [:]) { $0[$1.accountID, default: 0] += $1.unreadCount }
        today = inInbox.filter { model.calendar.isDate($0.date, inSameDayAs: model.now) }.count
        flagged = inInbox.filter(\.isFlagged).count
        drafts = model.messages.filter { !draftIDs.isDisjoint(with: $0.mailboxIDs) }.count
        subscriptions = model.subscriptions.count
        needsApproval = model.outbox.filter { $0.needsApproval && $0.approvedAt == nil }.count

        let count = model.accounts.count
        let noun = count == 1 ? "account" : "accounts"
        if let oldest = model.accounts.compactMap(\.lastSyncedAt).min() {
            syncFooter = "\(count) \(noun) synced \(AppFormat.relative(oldest, now: model.now, model.calendar))"
        } else {
            syncFooter = "\(count) \(noun), not synced yet"
        }
    }
}
