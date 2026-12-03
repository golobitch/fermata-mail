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
    /// Dark mode, DM6: the person's choice for this email (spec section 13, "Show original"). It
    /// changes the body only where the rule darkens it, in dark (`showsOriginal`).
    public let bodyChoice: BodyChoice
    /// Whether the body is darkened in the pane's appearance: plain text, or HTML that `BodyDrawing`
    /// draws darkened. HTML that darkening can't read is shown in its own colours, so it is not.
    let isDarkened: Bool
    let senderAddress: String

    /// `appearance` is the one the pane is drawn in, which decides whether "Show original" is
    /// offered; light unless given, as before dark mode.
    public init?(messageID: Message.ID, model: AppModel, appearance: Appearance = .light) {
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

        switch body {
        case .html(let html): isDarkened = BodyDrawing(ofSanitisedHTML: html, in: appearance) == .darkened
        case .paragraphs: isDarkened = appearance == .dark
        case .loading: isDarkened = false
        }
        senderAddress = message.from.address
        let forSender = model.originalColoursSenders.contains(message.from.address.lowercased())
        let original = model.originalColoursForEmail[messageID] ?? forSender
        bodyChoice = !original ? .asTheRuleSays : forSender ? .originalForSender : .originalForThisEmail
    }

    public enum Body: Equatable {
        case html(String)
        case paragraphs([String])
        case loading
    }

    /// How a body shows (DM6): as the rule sorts it, or in its original colours because the person
    /// asked for this email, or for every email from its sender.
    public enum BodyChoice: Equatable, Sendable {
        case asTheRuleSays, originalForThisEmail, originalForSender
    }

    /// Whether the body is drawn in its original colours, on a light page, with the bar above it.
    public var showsOriginal: Bool { isDarkened && bodyChoice != .asTheRuleSays }

    /// The header button: offered only in dark, on an email the rule darkens (DarkMain.dc.html).
    public var showOriginalLabel: String? {
        guard isDarkened else { return nil }
        return showsOriginal ? "Back to dark" : "Show original"
    }

    /// The bar's line, while the email shows in its original colours.
    public var originalLine: String? {
        guard showsOriginal else { return nil }
        return bodyChoice == .originalForSender
            ? "Mail from \(senderName) now always opens in its original colours."
            : "Showing this email in its original colours."
    }

    /// The bar's button.
    public var alwaysLabel: String? {
        guard showsOriginal else { return nil }
        return bodyChoice == .originalForSender ? "Undo" : "Always for \(senderName)"
    }

    /// "Show original" or "Back to dark": this email only, while Fermata runs (Q5). Back to dark
    /// leaves its sender's choice as it is.
    public func toggleOriginal(in model: AppModel) {
        model.originalColoursForEmail[messageID] = !showsOriginal
    }

    /// "Always for" the sender, or "Undo", which leaves this email in its original colours, as
    /// before Always was asked for.
    public func toggleAlways(in model: AppModel) {
        if bodyChoice == .originalForSender {
            model.originalColoursForEmail[messageID] = true
            model.setOriginalColours(false, for: senderAddress)
        } else {
            model.setOriginalColours(true, for: senderAddress)
        }
    }

    /// Paragraphs are separated by a blank line.
    static func paragraphs(of text: String) -> [String] {
        text.components(separatedBy: "\n\n")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
    }

    static func initials(of name: String) -> String {
        let letters = name.split(separator: " ").prefix(2).compactMap(\.first)
        return letters.isEmpty ? "?" : String(letters).uppercased()
    }
}
