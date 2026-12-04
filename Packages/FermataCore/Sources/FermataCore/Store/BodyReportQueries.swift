import Foundation
import GRDB

/// One message as the body report reads it (dark mode, DM1): who sent it, and its body if it is
/// downloaded. Nothing else is read, so the report has no subject, date or recipient to print.
public struct BodyReportRow: Sendable, Hashable {
    public enum Body: Sendable, Hashable {
        case notDownloaded
        /// Downloaded with no HTML: the reading pane shows the plain text.
        case plainText
        /// The sanitised HTML, as the store holds it.
        case html(String)
    }

    public var from: EmailAddress
    public var body: Body

    public init(from: EmailAddress, body: Body) {
        self.from = from
        self.body = body
    }

    /// A message held in memory (the fixture set), read as the store query reads one.
    public init(from: EmailAddress, stored: MessageBody?) {
        self.init(from: from, body: Body(downloaded: stored != nil, html: stored?.sanitizedHTML))
    }
}

extension BodyReportRow.Body {
    /// HTML when there is any, as the reading pane decides.
    init(downloaded: Bool, html: String?) {
        if !downloaded {
            self = .notDownloaded
        } else {
            self = html.map(Self.html) ?? .plainText
        }
    }
}

/// The rows behind the body report: every message, with its sender and its body. Meant for a
/// store opened with `AppDatabase.openReadOnly(at:)`.
public struct BodyReportQueries: Sendable {
    let database: AppDatabase

    public init(_ database: AppDatabase) {
        self.database = database
    }

    /// Hands `use` every message once, inside one read. Each row is read from the database when
    /// `use` reaches it, so one body at a time is in memory: all of them can run to gigabytes.
    public func withRows<T>(_ use: (BodyReportRows) throws -> T) throws -> T {
        try database.writer.read { db in
            let rows = BodyReportRows(try Row.fetchCursor(db, sql: Self.sql))
            let result = try use(rows)
            if let error = rows.error { throw error }
            return result
        }
    }

    private static let sql = """
        SELECT json_extract(message.from_address, '$.name') AS name,
               json_extract(message.from_address, '$.address') AS address,
               message_body.id IS NOT NULL AS downloaded,
               message_body.sanitized_html AS html
        FROM message LEFT JOIN message_body ON message_body.message_id = message.id
        """
}

/// The messages of one read, in a single pass. A database error ends the sequence early, and
/// `BodyReportQueries.withRows` throws it.
///
/// It reads through a database cursor that is valid only inside the `withRows` closure that
/// hands it over: read it there, and never keep it or read it after that closure returns.
public final class BodyReportRows: Sequence, IteratorProtocol {
    private let cursor: RowCursor
    fileprivate private(set) var error: (any Error)?

    fileprivate init(_ cursor: RowCursor) {
        self.cursor = cursor
    }

    public func next() -> BodyReportRow? {
        guard error == nil else { return nil }
        do {
            guard let row = try cursor.next() else { return nil }
            let from = EmailAddress(name: row["name"], address: row["address"] ?? "")
            return BodyReportRow(from: from, body: .init(downloaded: row["downloaded"], html: row["html"]))
        } catch {
            self.error = error
            return nil
        }
    }
}
