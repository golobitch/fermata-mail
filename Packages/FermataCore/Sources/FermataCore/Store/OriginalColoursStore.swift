import Foundation
import GRDB

/// Dark mode, DM6: "Always for" a sender (spec section 13, "Show original"). Fermata-only state,
/// kept by lower-cased address like the remote-content allow list, keyed by UUID with a
/// modified-at, so it can sync in v2. Undo keeps the row, with `original` false and a new
/// modified-at, so a sync can tell the later choice by its time (plan call 8).
extension MailStore {
    /// Sets whether the sender's mail always opens in its original colours, and stamps the time.
    public func setOriginalColours(_ original: Bool, for address: String) throws {
        try writer.write { db in
            try db.execute(
                sql: """
                    INSERT INTO original_colours_sender (id, address, original, modified_at) VALUES (?, ?, ?, ?)
                    ON CONFLICT(address) DO UPDATE SET original = excluded.original, modified_at = excluded.modified_at
                    """,
                arguments: [UUID(), address.lowercased(), original, Date()])
        }
    }

    public func showsOriginalColours(for address: String) throws -> Bool {
        try writer.read { db in
            try Bool.fetchOne(db, sql: "SELECT original FROM original_colours_sender WHERE address = ?", arguments: [address.lowercased()]) ?? false
        }
    }
}
