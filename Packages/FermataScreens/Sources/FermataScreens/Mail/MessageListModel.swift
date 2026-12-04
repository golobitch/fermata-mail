import FermataCore
import Foundation

public nonisolated enum MessageFilter: CaseIterable, Hashable, Sendable {
    case all, unread, hasDate, attachments

    public var title: String {
        switch self {
        case .all: "All"
        case .unread: "Unread"
        case .hasDate: "Has a date"
        case .attachments: "Attachments"
        }
    }
}

/// One message as the list draws it.
public nonisolated struct MessageRowItem: Hashable, Identifiable, Sendable {
    public let id: Message.ID
    public let sender: String
    public let accountLabel: String
    public let accountColorHex: String
    public let timeLabel: String
    public let subject: String
    public let snippet: String
    public let dateChip: String?
    public let fileChip: String?
    public let isUnread: Bool

    var hasChips: Bool { dateChip != nil || fileChip != nil }
}

public nonisolated enum MessageListRow: Hashable, Identifiable, Sendable {
    case group(String)
    case message(MessageRowItem)

    public var id: String {
        switch self {
        case .group(let title): "group:\(title)"
        case .message(let item): item.id.uuidString
        }
    }
}

/// Builds the message list's rows from the models (Main.dc.html, messages section).
public enum MessageListModel {
    /// `matching` holds the store's search results, from every mailbox, and replaces the view's own
    /// list while a search is on; `nil` when the search field is empty.
    static func rows(_ selection: MailboxSelection, filter: MessageFilter, matching: Set<Message.ID>? = nil, model: AppModel) -> [MessageListRow] {
        let calendar = model.calendar
        let now = model.now
        let inboxes = model.mailboxIDs(role: .inbox)
        let drafts = model.mailboxIDs(role: .drafts)
        let sent = model.mailboxIDs(role: .sent)
        let accounts = Dictionary(uniqueKeysWithValues: model.accounts.map { ($0.id, $0) })
        let chips = dateChips(model)
        // Task 2.4 (answer 2): a snoozed message is hidden until its time, then returns to the
        // top of its inbox, sorted by when it came back, until it is opened.
        var snoozedUntil: [SnoozeKey: Date] = [:]
        for snooze in model.snoozes {
            snoozedUntil[SnoozeKey(accountID: snooze.accountID, messageIDHeader: snooze.messageIDHeader)] = snooze.until
        }
        func until(_ message: Message) -> Date? {
            snoozedUntil.isEmpty ? nil : snoozedUntil[SnoozeKey(accountID: message.accountID, messageIDHeader: message.messageIDHeader)]
        }
        func listDate(_ message: Message) -> Date {
            guard let returned = until(message), returned <= now else { return message.date }
            return max(returned, message.date)
        }
        var files: [Message.ID: String] = [:]
        for attachment in model.attachments where files[attachment.messageID] == nil {
            files[attachment.messageID] = attachment.filename
        }
        let today = calendar.startOfDay(for: now)
        let tomorrow = calendar.date(byAdding: .day, value: 1, to: today) ?? today
        let yesterday = calendar.date(byAdding: .day, value: -1, to: today) ?? today
        let weekAgo = calendar.date(byAdding: .day, value: -6, to: today) ?? today

        // A search reaches every mailbox, Archive included; without one the view decides.
        let selected = model.messages.filter { message in
            if let matching { return matching.contains(message.id) }
            let inInbox = !inboxes.isDisjoint(with: message.mailboxIDs)
            if selection != .snoozed, let until = until(message), until > now { return false }
            switch selection {
            case .allInboxes: return inInbox
            case .today: return inInbox && message.date >= today && message.date < tomorrow
            case .flagged: return inInbox && message.isFlagged
            case .snoozed: return until(message).map { $0 > now } ?? false
            case .drafts: return !drafts.isDisjoint(with: message.mailboxIDs)
            case .sent: return !sent.isDisjoint(with: message.mailboxIDs)
            case .account(let id): return inInbox && message.accountID == id
            case .folder(let id): return message.mailboxIDs.contains(id)
            // The Outbox lists sends, not messages (OutboxModel).
            case .outbox: return false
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
        .map { (message: $0, date: listDate($0)) }
        .sorted { $0.date > $1.date }

        // Newest first, so days arrive in order: work out each day's title and time label
        // once per day, not once per message (100,000 messages span a few hundred days).
        var rows: [MessageListRow] = []
        rows.reserveCapacity(selected.count + 64)
        var dayStart = Date.distantFuture
        var dayEnd = Date.distantFuture
        var dayLabel = ""
        for (message, date) in selected {
            if date < dayStart || date >= dayEnd {
                dayStart = calendar.startOfDay(for: date)
                dayEnd = calendar.date(byAdding: .day, value: 1, to: dayStart) ?? dayStart
                let title = dayStart == today ? "Today" : dayStart == yesterday ? "Yesterday" : AppFormat.longDay(dayStart, calendar)
                dayLabel = dayStart >= weekAgo ? AppFormat.weekday(dayStart, calendar) : AppFormat.shortDay(dayStart, calendar)
                rows.append(.group(title))
            }
            let account = accounts[message.accountID]
            rows.append(.message(MessageRowItem(
                id: message.id,
                sender: message.from.name ?? message.from.address,
                accountLabel: account?.displayName ?? "",
                accountColorHex: account?.colorHex ?? AccountColours.unknown,
                timeLabel: dayStart == today ? AppFormat.time(date, calendar) : dayLabel,
                subject: message.subject.isEmpty ? "(No subject)" : message.subject,
                snippet: message.snippet,
                dateChip: chips[message.id],
                fileChip: files[message.id],
                isUnread: !message.isRead)))
        }
        return rows
    }

    /// Group rows 28 in both layouts. Split: message rows 72, or 98 with a chip row (mock
    /// padding 8 + 9, three 13 pt lines at 1.35, chip row 5 + 20). List only: every message
    /// row is one 32 pt line, its chips on the same line (MainCompact.dc.html).
    public static func height(of row: MessageListRow, layout: MailLayout = .split) -> CGFloat {
        switch (row, layout) {
        case (.group, _): 28
        case (.message, .list): 32
        case (.message(let item), .split): item.hasChips ? 98 : 72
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

    /// A snooze names its message by account and Message-ID header (task 1.0b).
    private struct SnoozeKey: Hashable {
        let accountID: Account.ID
        let messageIDHeader: String
    }

    static func chip(_ date: Date, allDay: Bool, _ calendar: Calendar) -> String {
        allDay ? AppFormat.shortDay(date, calendar) : "\(AppFormat.shortDay(date, calendar)), \(AppFormat.time(date, calendar))"
    }
}
