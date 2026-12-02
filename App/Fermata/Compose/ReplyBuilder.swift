import AppKit
import FermataCore
import FermataScreens
import FermataSync

/// How a new message, a reply, a reply to all and a forward start (task 2.5b).
enum ReplyBuilder {
    /// The draft, and the text the editor opens with (a reply's quote marked for the HTML writer).
    struct Start {
        let draft: Draft
        let text: NSAttributedString
    }

    static func new(account: Account) -> Start {
        start(account: account.id, from: account.address, to: [], cc: [], subject: "",
              text: NSAttributedString(string: "", attributes: ComposeEditor.bodyAttributes), inReplyTo: nil, references: [])
    }

    /// To the message's Reply-To if it names one, else its sender (final review I7); with `all`
    /// to everyone on the message too, never to your own addresses and never twice. A reply to
    /// your own message goes to its recipients.
    static func reply(to message: Message, body: MessageBody?, references: [String], all: Bool, from: String,
                      ownAddresses: Set<String>, calendar: Calendar) -> Start {
        let own = Set(ownAddresses.map { $0.lowercased() })
        let isMine = { (address: EmailAddress) in own.contains(address.address.lowercased()) }
        let replyTo = (message.replyTo ?? []).filter { !isMine($0) }
        var to = !replyTo.isEmpty ? replyTo : isMine(message.from) ? message.to.filter { !isMine($0) } : [message.from]
        var cc: [EmailAddress] = []
        if all {
            to = unique(to + message.to.filter { !isMine($0) })
            let taken = Set(to.map { $0.address.lowercased() })
            cc = unique(message.cc.filter { !isMine($0) && !taken.contains($0.address.lowercased()) })
        }
        let header = "On \(dateText(message.date, calendar)), \(message.from.name ?? message.from.address) wrote:"
        let quote = [header] + lines(of: body, message)
        var quoteAttributes = ComposeEditor.bodyAttributes
        quoteAttributes[.fermataQuote] = 1
        let text = NSMutableAttributedString(string: "\n\n", attributes: ComposeEditor.bodyAttributes)
        text.append(NSAttributedString(string: quote.joined(separator: "\n"), attributes: quoteAttributes))
        var chain = references.filter { $0 != message.messageIDHeader }
        chain.append(message.messageIDHeader)
        return start(account: message.accountID, from: from, to: to, cc: cc, subject: prefixed("Re: ", message.subject, already: ["re:"]),
                     text: text, inReplyTo: message.messageIDHeader, references: chain)
    }

    /// The original's headers and text below a "Forwarded message" line. Its attachments join
    /// once Fermata can fetch them (task 2.8).
    static func forward(_ message: Message, body: MessageBody?, from: String, calendar: Calendar) -> Start {
        let recipients = message.to.map(addressText).joined(separator: ", ")
        let block = [
            "---------- Forwarded message ----------",
            "From: \(addressText(message.from))",
            "Date: \(dateText(message.date, calendar))",
            "Subject: \(message.subject)",
            "To: \(recipients)",
            "",
        ] + lines(of: body, message)
        let text = NSAttributedString(string: "\n\n" + block.joined(separator: "\n"), attributes: ComposeEditor.bodyAttributes)
        return start(account: message.accountID, from: from, to: [], cc: [], subject: prefixed("Fwd: ", message.subject, already: ["fwd:", "fw:"]),
                     text: text, inReplyTo: nil, references: [])
    }

    private static func start(account: Account.ID, from: String, to: [EmailAddress], cc: [EmailAddress], subject: String,
                              text: NSAttributedString, inReplyTo: String?, references: [String]) -> Start {
        let written = HTMLWriter.write(text)
        let domain = from.split(separator: "@").last.map(String.init) ?? "fermata.invalid"
        let draft = Draft(id: UUID(), accountID: account, messageIDHeader: MIMEBuilder.newMessageID(domain: domain),
                          to: to, cc: cc, bcc: [], subject: subject, html: written.html, plainText: written.plainText,
                          attachments: [], inReplyTo: inReplyTo, references: references, modifiedAt: Date())
        return Start(draft: draft, text: text)
    }

    private static func lines(of body: MessageBody?, _ message: Message) -> [String] {
        (body?.plainText ?? message.snippet).replacing("\r\n", with: "\n").components(separatedBy: "\n")
    }

    private static func prefixed(_ prefix: String, _ subject: String, already: [String]) -> String {
        let lowered = subject.lowercased()
        return already.contains { lowered.hasPrefix($0) } ? subject : prefix + subject
    }

    private static func unique(_ addresses: [EmailAddress]) -> [EmailAddress] {
        var seen: Set<String> = []
        return addresses.filter { seen.insert($0.address.lowercased()).inserted }
    }

    private static func addressText(_ address: EmailAddress) -> String {
        address.name.map { "\($0) <\(address.address)>" } ?? address.address
    }

    /// "Thu 3 Dec 2026, at 09:42", in the app's calendar.
    static func dateText(_ date: Date, _ calendar: Calendar) -> String {
        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.locale = Locale(identifier: "en_GB")
        formatter.dateFormat = "EEE d MMM yyyy"
        let day = formatter.string(from: date)
        formatter.dateFormat = "HH:mm"
        return "\(day), at \(formatter.string(from: date))"
    }
}

/// Task 2.5b: "Undo" in the Sending banner takes the send back while it waits.
enum SendUndo {
    /// The draft to reopen, or nil once the send has started.
    static func undo(_ model: AppModel) -> Draft.ID? {
        guard let pending = model.pendingSend else { return nil }
        model.pendingSend = nil
        guard model.syncController?.cancel(pending.actionID) == true else { return nil }
        return pending.draftID
    }
}
