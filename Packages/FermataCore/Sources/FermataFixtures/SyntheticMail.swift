import FermataCore
import Foundation

/// Deterministic messages for the 100,000-row scroll check.
public enum SyntheticMail {
    /// Messages newest first, ten minutes apart, ending at `endingAt`. Rows 0 to 2 are the
    /// RF0-3 edge cases: row 0 has an empty subject, row 1 a 200-character subject, and
    /// row 2 a sender with no display name.
    public static func messages(
        count: Int, accountID: UUID, mailboxID: UUID, threadID: UUID, endingAt: Date
    ) -> [Message] {
        (0..<count).map { index in
            let sender = index % 50
            let address = "sender\(sender)@synthetic.example"
            return Message(
                id: UUID(uuidString: String(format: "00000004-0000-0000-0001-%012d", index))!,
                accountID: accountID, threadID: threadID, mailboxIDs: [mailboxID],
                providerID: "synthetic-\(index)", messageIDHeader: "<synthetic-\(index)@synthetic.example>",
                from: EmailAddress(name: index == 2 ? nil : "Sender \(sender)", address: address),
                to: [], cc: [], subject: subject(for: index),
                snippet: "Preview text for synthetic message \(index).",
                date: endingAt.addingTimeInterval(-600 * Double(index + 1)),
                isRead: index % 3 != 0, isFlagged: false)
        }
    }

    private static func subject(for index: Int) -> String {
        switch index {
        case 0: ""
        case 1: String(String(repeating: "Quarterly planning notes and follow-ups ", count: 6).prefix(200))
        default: "Synthetic message \(index)"
        }
    }
}
