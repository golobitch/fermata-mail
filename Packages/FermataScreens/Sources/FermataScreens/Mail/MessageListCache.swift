import FermataCore
import Foundation

/// Holds built message-list rows so the list is rebuilt only when the mailbox, the filter or
/// the models it draws from change, never on selection (final review #1: at 100,000 messages a
/// rebuild costs a noticeable fraction of a second).
public final class MessageListCache {
    public struct Rows {
        public let rows: [MessageListRow]
        /// Changes whenever `rows` is rebuilt; the table reloads only then.
        public let version: Int
    }

    private struct Key: Hashable {
        let selection: MailboxSelection
        let filter: MessageFilter
        let matching: Set<Message.ID>?
    }

    private var revision = -1
    private var entries: [Key: Rows] = [:]
    private var nextVersion = 0
    private(set) var buildCount = 0

    public init() {}

    public func rows(_ selection: MailboxSelection, filter: MessageFilter, matching: Set<Message.ID>? = nil, model: AppModel) -> Rows {
        if model.listRevision != revision {
            revision = model.listRevision
            entries.removeAll()
        }
        let key = Key(selection: selection, filter: filter, matching: matching)
        if let cached = entries[key] { return cached }
        buildCount += 1
        nextVersion += 1
        let built = Rows(rows: MessageListModel.rows(selection, filter: filter, matching: matching, model: model), version: nextVersion)
        entries[key] = built
        return built
    }
}
