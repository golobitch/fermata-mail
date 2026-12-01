import Foundation
import GRDB

/// Threads mail by headers (task 1.6), inside the store's write transaction. A message joins
/// the thread of its parents, its children and its siblings (messages sharing an ancestor, even
/// one that is missing), never across accounts and never by subject alone. A message that
/// bridges threads merges them into the oldest. Gmail's own thread IDs take precedence.
enum Threading {
    static func thread(for incoming: IncomingMessage, account: UUID, _ db: Database) throws -> UUID {
        if let providerThreadID = incoming.providerThreadID {
            let existing = try UUID.fetchOne(
                db, sql: "SELECT id FROM thread WHERE account_id = ? AND provider_id = ?",
                arguments: [account, providerThreadID])
            return try existing ?? newThread(for: incoming, account: account, db)
        }
        let references = referenceHeaders(of: incoming)
        let related = references + [incoming.messageIDHeader].compactMap { $0 }
        guard !related.isEmpty else { return try newThread(for: incoming, account: account, db) }

        var arguments: StatementArguments = [account]
        var conditions: [String] = []
        if !references.isEmpty {
            conditions.append("message_id_header IN (\(databaseQuestionMarks(count: references.count)))")
            arguments += StatementArguments(references)
        }
        conditions.append("id IN (SELECT message_id FROM message_reference WHERE header IN (\(databaseQuestionMarks(count: related.count))))")
        arguments += StatementArguments(related)
        let threads = try UUID.fetchAll(
            db, sql: "SELECT DISTINCT thread_id FROM message WHERE account_id = ? AND (\(conditions.joined(separator: " OR ")))",
            arguments: arguments)

        switch threads.count {
        case 0:
            return try newThread(for: incoming, account: account, db)
        case 1:
            return threads[0]
        default:
            return try merge(threads, db)
        }
    }

    /// The headers a message points back to: References, then In-Reply-To if not already there.
    static func referenceHeaders(of incoming: IncomingMessage) -> [String] {
        var headers = incoming.references
        if let parent = incoming.inReplyTo, !headers.contains(parent) { headers.append(parent) }
        return headers
    }

    /// Sets the thread's subject to its earliest message's and its date to the latest; removes
    /// a thread with no messages left.
    static func refresh(_ thread: UUID, _ db: Database) throws {
        let count = try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM message WHERE thread_id = ?", arguments: [thread]) ?? 0
        if count == 0 {
            try db.execute(sql: "DELETE FROM thread WHERE id = ?", arguments: [thread])
            return
        }
        try db.execute(sql: """
            UPDATE thread SET
                subject = (SELECT subject FROM message WHERE thread_id = thread.id ORDER BY date ASC LIMIT 1),
                last_message_at = (SELECT max(date) FROM message WHERE thread_id = thread.id)
            WHERE id = ?
            """, arguments: [thread])
    }

    private static func newThread(for incoming: IncomingMessage, account: UUID, _ db: Database) throws -> UUID {
        let thread = ThreadRecord(
            id: UUID(), accountID: account, providerID: incoming.providerThreadID,
            subject: incoming.subject, lastMessageAt: incoming.date)
        try thread.insert(db)
        return thread.id
    }

    /// Moves every message into the thread whose earliest message is oldest; drops the others.
    private static func merge(_ threads: [UUID], _ db: Database) throws -> UUID {
        let marks = databaseQuestionMarks(count: threads.count)
        let oldest = try UUID.fetchOne(
            db, sql: "SELECT thread_id FROM message WHERE thread_id IN (\(marks)) GROUP BY thread_id ORDER BY min(date) LIMIT 1",
            arguments: StatementArguments(threads)) ?? threads[0]
        let others = threads.filter { $0 != oldest }
        let otherMarks = databaseQuestionMarks(count: others.count)
        try db.execute(
            sql: "UPDATE message SET thread_id = ? WHERE thread_id IN (\(otherMarks))",
            arguments: [oldest] + StatementArguments(others))
        try db.execute(sql: "DELETE FROM thread WHERE id IN (\(otherMarks))", arguments: StatementArguments(others))
        return oldest
    }
}
