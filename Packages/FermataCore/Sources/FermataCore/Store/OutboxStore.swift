import Foundation
import GRDB

/// What Undo or Edit found when it tried to take a send back (send delay, plan call 1).
public enum SendWithdrawal: Equatable, Sendable {
    /// Removed before it began to go: nothing was sent.
    case withdrawn(draftID: UUID)
    /// Claimed at least once: it is going, or has gone.
    case started
    /// No such send: already withdrawn, or cleared.
    case missing
}

/// Task 2.1: the outbox (spec section 5). Actions run in `position` order per account; one that
/// awaits approval, isn't due yet, or has failed is skipped, not waited on (plan call 2).
///
/// Send delay: the runner's claim, Undo and Edit's withdrawal and Send now are each decided in
/// one write. The database has one writer, so a claim and a withdrawal can't both win, and a
/// send that has begun to go (running, done or failed, or tried before) is never taken back.
extension MailStore {
    public func enqueue(_ action: OutboxAction) throws {
        try writer.write { db in try Self.insert(action, db) }
    }

    /// Queues a send unless the draft already has one queued or running (send delay, plan call
    /// 2). It is due `delay` seconds after `now`; 0 means due at once.
    public func enqueueSend(
        draftID: UUID, account: Account.ID, origin: OutboxAction.Origin, needsApproval: Bool, at now: Date, delay: Int
    ) throws -> OutboxAction.ID? {
        try writer.write { db in
            let live = try OutboxRecord.filter(Column("state") == "queued" || Column("state") == "running").fetchAll(db)
            guard !live.contains(where: { $0.kind == .send(draftID: draftID) }) else { return nil }
            let action = OutboxAction(id: UUID(), accountID: account, kind: .send(draftID: draftID), origin: origin,
                                      needsApproval: needsApproval, approvedAt: nil, state: .queued, createdAt: now,
                                      modifiedAt: now, notBefore: now.addingTimeInterval(TimeInterval(delay)))
            try Self.insert(action, db)
            return action.id
        }
    }

    private static func insert(_ action: OutboxAction, _ db: Database) throws {
        let last = try Int64.fetchOne(db, sql: "SELECT MAX(position) FROM outbox") ?? 0
        try OutboxRecord(action, position: last + 1).insert(db)
    }

    /// The account's actions, in queue order.
    public func outbox(account: Account.ID) throws -> [OutboxAction] {
        try writer.read { db in
            try OutboxRecord.filter(Column("account_id") == account).order(Column("position")).fetchAll(db).map(\.model)
        }
    }

    /// The first action that can run, marked running in the same write, so Undo can't take it
    /// back between the two (send delay, plan call 1).
    public func claimNext(account: Account.ID, now: Date) throws -> OutboxAction? {
        try writer.write { db in
            guard var record = try Self.runnable(account: account, now: now).fetchOne(db) else { return nil }
            let claimed = try OutboxRecord.filter(key: record.id).filter(Column("state") == "queued")
                .updateAll(db, Column("state").set(to: "running"), Column("modified_at").set(to: now))
            guard claimed == 1 else { return nil }
            record.state = "running"
            record.modifiedAt = now
            return record.model
        }
    }

    /// Undo and Edit (send delay, plan call 1): the send is deleted in the same write that finds
    /// it hasn't begun to go. Its draft stays.
    public func withdrawSend(_ id: OutboxAction.ID) throws -> SendWithdrawal {
        try writer.write { db in
            guard let record = try OutboxRecord.fetchOne(db, key: id), case .send(let draftID) = record.kind else { return .missing }
            guard !Self.hasBegun(record) else { return .started }
            try record.delete(db)
            return .withdrawn(draftID: draftID)
        }
    }

    /// Edit on a send that has been tried (owner's answer 4): the retry is deleted in the same
    /// write that finds it queued, whatever its tries, so the runner can't be sending it. Its
    /// draft stays. Only Edit on a tried send uses it: an earlier try may have reached the server,
    /// so it never means "nothing was sent".
    public func withdrawRetry(_ id: OutboxAction.ID) throws -> SendWithdrawal {
        try writer.write { db in
            guard let record = try OutboxRecord.fetchOne(db, key: id), case .send(let draftID) = record.kind else { return .missing }
            guard record.state == "queued" else { return .started }
            try record.delete(db)
            return .withdrawn(draftID: draftID)
        }
    }

    /// Send now (send delay, plan call 1): a send that hasn't begun to go falls due at `now`.
    /// `false` once it has begun, or when it is gone. It queues nothing, so pressing it twice,
    /// or with Undo, can't make a second copy.
    public func sendNow(_ id: OutboxAction.ID, at now: Date) throws -> Bool {
        try writer.write { db in
            guard var record = try OutboxRecord.fetchOne(db, key: id), case .send = record.kind, !Self.hasBegun(record) else {
                return false
            }
            if record.notBefore.map({ $0 > now }) ?? false {
                record.notBefore = now
                record.modifiedAt = now
                try record.update(db)
            }
            return true
        }
    }

    /// An agent's action approved in the app (spec section 8). An approved send waits the delay
    /// set at that moment, counted from the approval (send delay, plan call 13).
    public func approve(_ id: OutboxAction.ID, at date: Date, sendDelay: Int) throws {
        try update(id) { record in
            record.approvedAt = date
            if case .send = record.kind { record.notBefore = date.addingTimeInterval(TimeInterval(sendDelay)) }
        }
    }

    /// What can run: the account's queued actions, approved if they need it and due by `now`,
    /// in queue order.
    private static func runnable(account: Account.ID, now: Date) -> QueryInterfaceRequest<OutboxRecord> {
        OutboxRecord
            .filter(Column("account_id") == account && Column("state") == "queued")
            .filter(Column("needs_approval") == false || Column("approved_at") != nil)
            .filter(Column("not_before") == nil || Column("not_before") <= now)
            .order(Column("position"))
    }

    /// Send delay, plan call 1: claimed at least once. A try that failed may have reached the
    /// server, so a queued send with attempts counts too.
    private static func hasBegun(_ record: OutboxRecord) -> Bool {
        record.state != "queued" || record.attempts > 0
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

    /// Back in the queue after an error, to run again after the wait. `tried` counts the try in
    /// the same write, so a send that began to go is never back in the queue with no tries.
    public func markQueued(_ id: OutboxAction.ID, tried: Bool) throws {
        try update(id) {
            $0.state = "queued"
            if tried { $0.attempts += 1 }
        }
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

    /// When the account's next held action falls due (task 2.4): the earliest time among the
    /// queued actions that can run once due. It may have passed already, when an action fell due
    /// after the runner last looked; the runner then claims it instead of waiting.
    public func nextDue(account: Account.ID) throws -> Date? {
        try writer.read { db in
            try Date.fetchOne(db, OutboxRecord
                .filter(Column("account_id") == account && Column("state") == "queued")
                .filter(Column("needs_approval") == false || Column("approved_at") != nil)
                .select(min(Column("not_before"))))
        }
    }

    /// At start: an action left running was interrupted, and runs again (it is safe to replay).
    /// The interrupted run counts as a try: a send may have reached the server before the stop.
    public func requeueInterrupted(account: Account.ID) throws {
        _ = try writer.write { db in
            try OutboxRecord.filter(Column("account_id") == account && Column("state") == "running")
                .updateAll(db, Column("state").set(to: "queued"), Column("attempts").set(to: Column("attempts") + 1),
                           Column("modified_at").set(to: Date()))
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
