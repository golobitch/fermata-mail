import FermataCore
import Foundation

nonisolated enum MessageFilter: CaseIterable, Hashable, Sendable {
    case all, unread, hasDate, attachments

    var title: String {
        switch self {
        case .all: "All"
        case .unread: "Unread"
        case .hasDate: "Has a date"
        case .attachments: "Attachments"
        }
    }
}

/// One message as the list draws it.
nonisolated struct MessageRowItem: Hashable, Identifiable, Sendable {
    let id: Message.ID
    let sender: String
    let accountLabel: String
    let accountColorHex: String
    let timeLabel: String
    let subject: String
    let snippet: String
    let dateChip: String?
    let fileChip: String?
    let isUnread: Bool

    var hasChips: Bool { dateChip != nil || fileChip != nil }
}

nonisolated enum MessageListRow: Hashable, Identifiable, Sendable {
    case group(String)
    case message(MessageRowItem)

    var id: String {
        switch self {
        case .group(let title): "group:\(title)"
        case .message(let item): item.id.uuidString
        }
    }
}

/// Builds the message list's rows from the models (Main.dc.html, messages section).
enum MessageListModel {
    static func rows(_ selection: MailboxSelection, filter: MessageFilter, model: AppModel) -> [MessageListRow] {
        let calendar = model.calendar
        let now = model.now
        let inboxes = model.mailboxIDs(role: .inbox)
        let accounts = Dictionary(uniqueKeysWithValues: model.accounts.map { ($0.id, $0) })
        let chips = dateChips(model)
        var files: [Message.ID: String] = [:]
        for attachment in model.attachments where files[attachment.messageID] == nil {
            files[attachment.messageID] = attachment.filename
        }

        let selected = model.messages.filter { message in
            let inInbox = !inboxes.isDisjoint(with: message.mailboxIDs)
            switch selection {
            case .allInboxes: return inInbox
            case .today: return inInbox && calendar.isDate(message.date, inSameDayAs: now)
            case .flagged: return inInbox && message.isFlagged
            case .snoozed: return message.snoozedUntil != nil
            case .drafts: return !model.mailboxIDs(role: .drafts).isDisjoint(with: message.mailboxIDs)
            case .sent: return !model.mailboxIDs(role: .sent).isDisjoint(with: message.mailboxIDs)
            case .account(let id): return inInbox && message.accountID == id
            }
        }
        .filter { message in
            switch filter {
            case .all: true
            case .unread: !message.isRead
            case .hasDate: chips[message.id] != nil
            case .attachments: files[message.id] != nil
            }
        }
        .sorted { $0.date > $1.date }

        let today = calendar.startOfDay(for: now)
        let yesterday = calendar.date(byAdding: .day, value: -1, to: today) ?? today
        let weekAgo = calendar.date(byAdding: .day, value: -6, to: today) ?? today

        var rows: [MessageListRow] = []
        var currentDay: Date?
        for message in selected {
            let day = calendar.startOfDay(for: message.date)
            if day != currentDay {
                currentDay = day
                let title = day == today ? "Today" : day == yesterday ? "Yesterday" : AppFormat.longDay(day, calendar)
                rows.append(.group(title))
            }
            let account = accounts[message.accountID]
            let timeLabel =
                day == today ? AppFormat.time(message.date, calendar)
                : day >= weekAgo ? AppFormat.weekday(message.date, calendar)
                : AppFormat.shortDay(message.date, calendar)
            rows.append(.message(MessageRowItem(
                id: message.id,
                sender: message.from.name ?? message.from.address,
                accountLabel: account?.displayName ?? "",
                accountColorHex: account?.colorHex ?? "#5E5E63",
                timeLabel: timeLabel,
                subject: message.subject.isEmpty ? "(No subject)" : message.subject,
                snippet: message.snippet,
                dateChip: chips[message.id],
                fileChip: files[message.id],
                isUnread: !message.isRead)))
        }
        return rows
    }

    /// Group rows 28; message rows 72, or 98 with a chip row (mock padding 8 + 9, three
    /// 13 pt lines at 1.35, chip row 5 + 20).
    static func height(of row: MessageListRow) -> CGFloat {
        switch row {
        case .group: 28
        case .message(let item): item.hasChips ? 98 : 72
        }
    }

    /// "Thu 3 Dec, 14:00" from the event a message created, else from its pending suggestion.
    static func dateChips(_ model: AppModel) -> [Message.ID: String] {
        let calendar = model.calendar
        var chips: [Message.ID: String] = [:]
        for suggestion in model.suggestions where suggestion.state == .pending {
            chips[suggestion.messageID] = chip(suggestion.start, allDay: suggestion.isAllDay, calendar)
        }
        for event in model.events {
            if let source = event.sourceMessageID {
                chips[source] = chip(event.start, allDay: event.isAllDay, calendar)
            }
        }
        return chips
    }

    static func chip(_ date: Date, allDay: Bool, _ calendar: Calendar) -> String {
        allDay ? AppFormat.shortDay(date, calendar) : "\(AppFormat.shortDay(date, calendar)), \(AppFormat.time(date, calendar))"
    }
}
