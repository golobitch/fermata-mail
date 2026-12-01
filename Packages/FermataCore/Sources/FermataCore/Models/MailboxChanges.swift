/// One batch of changes to one mailbox, written in a single transaction with its cursor (RF1-1).
public struct MailboxChanges: Sendable {
    public var accountID: Account.ID
    public var mailboxID: Mailbox.ID
    public var upserted: [IncomingMessage]
    public var removedRemoteUIDs: [String]
    /// Saved with the batch, so an interrupted sync resumes after the last batch it finished.
    public var cursor: String
    /// Set during a full resync: memberships written in it carry this generation.
    public var resyncGeneration: Int?
    /// Ends a full resync: the mailbox's memberships from older generations are dropped.
    public var finishesResync: Bool

    public init(
        accountID: Account.ID, mailboxID: Mailbox.ID, upserted: [IncomingMessage], removedRemoteUIDs: [String],
        cursor: String, resyncGeneration: Int?, finishesResync: Bool
    ) {
        self.accountID = accountID
        self.mailboxID = mailboxID
        self.upserted = upserted
        self.removedRemoteUIDs = removedRemoteUIDs
        self.cursor = cursor
        self.resyncGeneration = resyncGeneration
        self.finishesResync = finishesResync
    }
}
