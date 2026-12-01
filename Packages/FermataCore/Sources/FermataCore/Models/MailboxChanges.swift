/// New flags for a copy the store already holds (task 1.5): what an incremental sync mostly reports.
public struct FlagChange: Sendable, Hashable {
    public var remoteUID: String
    public var isRead: Bool
    public var isFlagged: Bool

    public init(remoteUID: String, isRead: Bool, isFlagged: Bool) {
        self.remoteUID = remoteUID
        self.isRead = isRead
        self.isFlagged = isFlagged
    }
}

/// One batch of changes to one mailbox, written in a single transaction with its cursor (RF1-1).
public struct MailboxChanges: Sendable {
    public var accountID: Account.ID
    public var mailboxID: Mailbox.ID
    public var upserted: [IncomingMessage]
    public var removedRemoteUIDs: [String]
    /// Applied only to copies the store knows; an unknown UID adds nothing.
    public var flagChanges: [FlagChange]
    /// Saved with the batch, so an interrupted sync resumes after the last batch it finished.
    public var cursor: String
    /// Set during a full resync: memberships written in it carry this generation.
    public var resyncGeneration: Int?
    /// Ends a full resync: the mailbox's memberships from older generations are dropped.
    public var finishesResync: Bool

    public init(
        accountID: Account.ID, mailboxID: Mailbox.ID, upserted: [IncomingMessage], removedRemoteUIDs: [String],
        flagChanges: [FlagChange] = [], cursor: String, resyncGeneration: Int?, finishesResync: Bool
    ) {
        self.accountID = accountID
        self.mailboxID = mailboxID
        self.upserted = upserted
        self.removedRemoteUIDs = removedRemoteUIDs
        self.flagChanges = flagChanges
        self.cursor = cursor
        self.resyncGeneration = resyncGeneration
        self.finishesResync = finishesResync
    }
}
