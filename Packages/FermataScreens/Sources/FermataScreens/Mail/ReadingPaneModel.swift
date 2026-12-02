import FermataCore
import Foundation

/// The reading pane for one message (Main.dc.html, main section).
public struct ReadingPaneModel {
    public let messageID: Message.ID
    public let subject: String
    public let senderName: String
    public let initials: String
    public let recipientsLine: String
    public let dateLabel: String
    let paragraphs: [String]
    /// How the body shows: sanitised HTML, plain paragraphs, or "Loading…" while it downloads.
    public let body: Body
    public let replyPlaceholder: String
    public let sendingFrom: String
    public let invite: InviteCardModel?

    public init?(messageID: Message.ID, model: AppModel) {
        guard let message = model.messages.first(where: { $0.id == messageID }) else { return nil }
        let calendar = model.calendar
        let account = model.account(message.accountID)
        self.messageID = messageID
        subject = message.subject.isEmpty ? "(No subject)" : message.subject
        senderName = message.from.name ?? message.from.address
        initials = Self.initials(of: senderName)

        let ownAddress = account?.address
        let others = (message.to + message.cc).filter { $0.address != ownAddress }.map { $0.name ?? $0.address }
        let includesMe = (message.to + message.cc).contains { $0.address == ownAddress }
        var names = includesMe ? ["you"] : []
        names += others.prefix(includesMe ? 2 : 3)
        let rest = others.count - (names.count - (includesMe ? 1 : 0))
        let listed = names.joined(separator: ", ")
        recipientsLine = rest > 0 ? "to \(listed) and \(rest) more" : "to \(listed)"

        let day = calendar.startOfDay(for: message.date)
        let today = calendar.startOfDay(for: model.now)
        let time = AppFormat.time(message.date, calendar)
        if day == today {
            dateLabel = "Today, \(time)"
        } else if calendar.date(byAdding: .day, value: 1, to: day) == today {
            dateLabel = "Yesterday, \(time)"
        } else {
            dateLabel = "\(AppFormat.shortDay(message.date, calendar)), \(time)"
        }

        let stored = model.body(of: messageID)
        paragraphs = stored?.plainText.map { Self.paragraphs(of: $0) } ?? [message.snippet]
        if let html = stored?.sanitizedHTML {
            body = .html(html)
        } else if stored == nil, model.loadsBodies {
            body = .loading
        } else {
            body = .paragraphs(paragraphs)
        }

        let firstName = senderName.split(separator: " ").first.map(String.init) ?? senderName
        replyPlaceholder = "Reply to \(firstName)…"
        sendingFrom = "Sending from \(account?.displayName ?? "")"
        invite = InviteCardModel(messageID: messageID, model: model)
    }

    public enum Body: Equatable {
        case html(String)
        case paragraphs([String])
        case loading
    }

    /// Paragraphs are separated by a blank line.
    public static func paragraphs(of text: String) -> [String] {
        text.components(separatedBy: "\n\n")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
    }

    static func initials(of name: String) -> String {
        let letters = name.split(separator: " ").prefix(2).compactMap(\.first)
        return letters.isEmpty ? "?" : String(letters).uppercased()
    }
}
