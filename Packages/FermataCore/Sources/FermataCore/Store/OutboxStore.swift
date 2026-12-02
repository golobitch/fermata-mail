import Foundation
import GRDB

/// Task 2.1: the outbox (spec section 5). Actions run in `position` order per account; one that
/// awaits approval, isn't due yet, or has failed is skipped, not waited on (plan call 2).
extension MailStore {
    public func enqueue(_ action: OutboxAction) throws {
        try writer.write { db in
            let last = try Int64.fetchOne(db, sql: "SELECT MAX(position) FROM outbox") ?? 0
            try OutboxRecord(action, position: last + 1).insert(db)
        }
    }

    /// The account's actions, in queue order.
    public func outbox(account: Account.ID) throws -> [OutboxAction] {
        try writer.read { db in
            try OutboxRecord.filter(Column("account_id") == account).order(Column("position")).fetchAll(db).map(\.model)
        }
    }

    public func nextRunnable(account: Account.ID, now: Date) throws -> OutboxAction? {
        try writer.read { db in
            try OutboxRecord
                .filter(Column("account_id") == account && Column("state") == "queued")
                .filter(Column("needs_approval") == false || Column("approved_at") != nil)
                .filter(Column("not_before") == nil || Column("not_before") <= now)
                .order(Column("position"))
                .fetchOne(db)?.model
        }
    }

    public func approve(_ id: OutboxAction.ID, at date: Date) throws {
        try update(id) { $0.approvedAt = date }
    }

    public func markRunning(_ id: OutboxAction.ID) throws {
        try update(id) { $0.state = "running" }
    }

    /// Also writes what the action did to the synced rows, in the same transaction (plan call 1).
    public func markDone(_ id: OutboxAction.ID) throws {
        try writer.write { db in
            guard var record = try OutboxRecord.fetchOne(db, key: id) else { return }
            record.state = "done"
            record.modifiedAt = Date()
            try record.update(db)
            try OutboxOverlay.confirm(record.model, db)
        }
    }

    /// Back in the queue after a transient error, to run again after the wait.
    public func markQueued(_ id: OutboxAction.ID) throws {
        try update(id) { $0.state = "queued" }
    }

    /// The person dismissed a failure notice (task 2.2).
    public func dismissFailed(_ id: OutboxAction.ID) throws {
        _ = try writer.write { db in try OutboxRecord.filter(Column("id") == id && Column("state") == "failed").deleteAll(db) }
    }

    public func markFailed(_ id: OutboxAction.ID, reason: String) throws {
        try update(id) {
            $0.state = "failed"
            $0.failureReason = reason
        }
    }

    /// Final review I3: back in the queue, not before `date`, one more attempt counted.
    public func retryLater(_ id: OutboxAction.ID, at date: Date) throws {
        try update(id) {
            $0.state = "queued"
            $0.notBefore = date
            $0.attempts += 1
        }
    }

    public func recordAttempt(_ id: OutboxAction.ID) throws {
        try update(id) { $0.attempts += 1 }
    }

    /// The earliest time after `now` that a held action falls due (undo send, task 2.4).
    public func nextDue(account: Account.ID, after now: Date) throws -> Date? {
        try writer.read { db in
            try Date.fetchOne(db, OutboxRecord
                .filter(Column("account_id") == account && Column("state") == "queued" && Column("not_before") > now)
                .filter(Column("needs_approval") == false || Column("approved_at") != nil)
                .select(min(Column("not_before"))))
        }
    }

    /// Removes a queued action (undo send); `false` once it has started or finished.
    public func cancel(_ id: OutboxAction.ID) throws -> Bool {
        try writer.write { db in
            try OutboxRecord.filter(Column("id") == id && Column("state") == "queued").deleteAll(db) > 0
        }
    }

    /// At start: an action left running was interrupted, and runs again (it is safe to replay).
    public func requeueInterrupted(account: Account.ID) throws {
        try writer.write { db in
            try OutboxRecord.filter(Column("account_id") == account && Column("state") == "running")
                .updateAll(db, Column("state").set(to: "queued"), Column("modified_at").set(to: Date()))
        }
    }

    private func update(_ id: OutboxAction.ID, _ change: (inout OutboxRecord) -> Void) throws {
        try writer.write { db in
            guard var record = try OutboxRecord.fetchOne(db, key: id) else { return }
            change(&record)
            record.modifiedAt = Date()
            try record.update(db)
        }
    }
}
