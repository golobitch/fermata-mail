import FermataCore
import Foundation

extension GmailMessage {
    /// The message as the store takes it, from `format=metadata` (task 3.3a). The headers go
    /// through `HeaderParser` as a header block; the date, snippet and flags are Gmail's.
    var incoming: IncomingMessage {
        // One line per header: a value can't start a header of its own.
        let block = (payload?.headers ?? []).map { header in
            "\(header.name): \(header.value.replacing(/[\r\n]+/, with: " "))\r\n"
        }.joined()
        let headers = HeaderParser.parse(Data(block.utf8))
        let labels = Set(labelIds ?? [])
        let date = internalDate.flatMap(Double.init).map { Date(timeIntervalSince1970: $0 / 1000) }
        var message = IncomingMessage(
            remoteUID: id,
            // Plan call 3: a message without one still shows once across its labels (RF3-5).
            messageIDHeader: headers.messageID.flatMap { $0.isEmpty ? nil : $0 } ?? "<gmail.\(id)@fermata.invalid>",
            inReplyTo: headers.inReplyTo, references: headers.references, providerThreadID: threadId,
            from: headers.from ?? EmailAddress(name: nil, address: ""), to: headers.to, cc: headers.cc,
            subject: headers.subject, snippet: HTMLText.decodeEntities(snippet ?? ""),
            date: date ?? headers.date ?? Date(timeIntervalSince1970: 0),
            isRead: !labels.contains("UNREAD"), isFlagged: labels.contains("STARRED"),
            listUnsubscribe: headers.listUnsubscribe, listUnsubscribePost: headers.listUnsubscribePost, listID: headers.listID,
            authentication: headers.authentication)
        message.replyTo = headers.replyTo
        return message
    }
}
