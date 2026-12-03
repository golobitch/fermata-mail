import FermataCore
import FermataFixtures
import FermataSync
import Foundation
import Observation

/// Everything on screen in phase 0: in-memory copies of the fixture set, plus navigation.
/// Phase 1 replaces the arrays with store observation.
@Observable public final class AppModel {
    /// The fixture instant, or in store mode the real time, moved on by `DayClock` (task 2.0c).
    public var now: Date { didSet { listRevision += 1 } }
    /// Gregorian, Monday first, the fixture zone, British English. Every date label uses it.
    public let calendar: Calendar
    public let screens: ScreenFixtures

    public var accounts: [Account] { didSet { listRevision += 1 } }
    public var mailboxes: [Mailbox] { didSet { listRevision += 1 } }
    var threads: [MailThread]
    public var messages: [Message] { didSet { listRevision += 1 } }
    /// Fixture bodies. In store mode it stays empty and `body(of:)` reads the store.
    var bodies: [MessageBody]
    /// Store mode: the messages whose body is downloaded (final review, I5).
    var bodiedMessageIDs: Set<Message.ID> = []
    /// Store mode: reads one body from the store.
    public var bodyReader: ((Message.ID) -> MessageBody?)?
    public var attachments: [Attachment] { didSet { listRevision += 1 } }
    var snoozes: [Snooze] { didSet { listRevision += 1 } }
    public var calendars: [EventCalendar]
    public var events: [Event] { didSet { listRevision += 1 } }
    var attendees: [Attendee]
    var suggestions: [Suggestion] { didSet { listRevision += 1 } }
    var outbox: [OutboxAction]
    /// Store mode: outbox actions that failed for good, for the notice (task 2.2). The fixture
    /// `outbox` above stays for the Needs approval screen until phase 7.
    public var failedActions: [OutboxAction] = []
    /// Sends that keep failing but are still being tried (final review I3).
    public var stalledSends: [OutboxAction] = []
    /// Task 2.5b: the send waiting out its undo window, for the Sending banner.
    public struct PendingSend: Equatable {
        public let actionID: OutboxAction.ID
        public let draftID: Draft.ID
        public let until: Date
    }
    public var pendingSend: PendingSend?
    /// Task 2.7: senders whose remote images load (lower-cased), and messages loaded once.
    public var remoteContentSenders: Set<String> = []
    public var loadedRemoteContent: Set<Message.ID> = []
    /// Dark mode, DM6 ("Show original", spec section 13): emails switched for this run only, never
    /// stored (Q5). True shows one in its original colours; false shows it as the rule says, even
    /// when its sender's mail always opens in its original colours.
    public var originalColoursForEmail: [Message.ID: Bool] = [:]
    /// Lower-cased addresses whose mail always opens in its original colours (DM6): the store's,
    /// through the snapshot, as the remote-content allow list's are; kept here only in fixture mode.
    public var originalColoursSenders: Set<String> = []
    /// Task 2.7a: inline images of opened messages, kept while the app runs (plan call 10).
    public var inlineParts: [Message.ID: [InlinePart]] = [:]
    /// Fetches a message's inline images; `nil` in fixture mode.
    public var inlinePartsLoader: ((Message.ID) async -> [InlinePart])?
    /// Bumped by the Search command (⌥⌘F) to put the cursor in the search field (task 2.6).
    public var searchFocusRequests = 0
    /// Where a draft's attached files are copied, one folder per draft (task 2.5c).
    var draftFilesFolder: URL = {
        let support = (try? FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true))
            ?? FileManager.default.temporaryDirectory
        return support.appending(path: "Fermata/Drafts", directoryHint: .isDirectory)
    }()
    /// A forward's original attachments, until its Compose window fetches them (final review I6).
    public var forwardedAttachments: [Draft.ID: [Attachment]] = [:]
    /// The editor text a new draft opens with (a reply's marked quote), until its window takes it.
    public var composeTexts: [Draft.ID: NSAttributedString] = [:]
    var syncStates: [SyncState]
    var subscriptions: [ListSubscription]
    var senderRules: [SenderRule]
    public var agentClients: [AgentClient]
    public var agentActivity: [AgentActivity]
    public var agentServerOn = true
    /// Bumped whenever anything the message list draws from changes (MessageListCache).
    public private(set) var listRevision = 0
    /// The day, week or month the Calendar screen shows.
    public var calendarNavigation: CalendarNavigation

    public let navigator = Navigator()
    /// The Mail layout and any later preferences (spec section 9). In memory unless the app
    /// passes a store, so tests never touch the real defaults.
    public let preferences: AppPreferences

    /// The Mail layout (spec section 6). Changing it closes an open message, so the new layout
    /// starts at its list with the selection kept; Split keeps only the first of several.
    public var mailLayout: MailLayout {
        get { preferences.mailLayout }
        set {
            preferences.mailLayout = newValue
            navigator.closeMessage()
            if newValue == .split { navigator.keepOneSelected() }
        }
    }

    /// The fixture set's accounts. In store mode the screens of later phases (Calendar,
    /// Subscriptions, Needs approval) still show fixture data and find its accounts here.
    let fixtureAccounts: [Account]
    /// Store matches for the search field; `nil` in fixture mode, where search doesn't filter.
    public var searcher: ((String) -> [Message.ID])?
    /// Asks for a message's body; `nil` in fixture mode.
    public var bodyLoader: ((Message.ID) -> Void)?
    /// The store, the sync engine and the Keychain; `nil` in fixture mode (task 1.9).
    public var syncController: SyncController?

    /// `syntheticMessageCount` extra messages go into the first account's inbox (the 100,000-row check).
    /// `now` replaces the fixture set's instant in store mode, where mail is real.
    public init(fixtures: FixtureSet, syntheticMessageCount: Int = 0, now: Date? = nil, preferences: AppPreferences? = nil) {
        self.preferences = preferences ?? AppPreferences(store: MemoryPreferenceStore())
        var calendar = Calendar(identifier: .gregorian)
        calendar.firstWeekday = 2
        calendar.timeZone = fixtures.timeZone
        calendar.locale = Locale(identifier: "en_GB")
        self.calendar = calendar
        let start = now ?? fixtures.now
        self.now = start
        screens = fixtures.screens
        accounts = fixtures.accounts
        fixtureAccounts = fixtures.accounts
        mailboxes = fixtures.mailboxes
        threads = fixtures.threads
        messages = fixtures.messages
        bodies = fixtures.bodies
        attachments = fixtures.attachments
        snoozes = fixtures.snoozes
        calendars = fixtures.calendars
        events = fixtures.events
        attendees = fixtures.attendees
        suggestions = fixtures.suggestions
        outbox = fixtures.outbox
        syncStates = fixtures.syncStates
        subscriptions = fixtures.subscriptions
        senderRules = fixtures.senderRules
        agentClients = fixtures.agentClients
        agentActivity = fixtures.agentActivity
        calendarNavigation = CalendarNavigation(anchor: start)

        if syntheticMessageCount > 0,
            let account = fixtures.accounts.first,
            let inbox = fixtures.mailboxes.first(where: { $0.accountID == account.id && $0.role == .inbox }),
            let thread = fixtures.threads.first(where: { $0.accountID == account.id })
        {
            messages += SyntheticMail.messages(
                count: syntheticMessageCount, accountID: account.id, mailboxID: inbox.id,
                threadID: thread.id, endingAt: fixtures.now)
        }
        navigator.selectedMessageID = fixtures.messages.first?.id
        navigator.selectedEventID = fixtures.events.first { $0.myResponse == .needsAction }?.id
    }

    public func account(_ id: Account.ID?) -> Account? {
        accounts.first { $0.id == id } ?? fixtureAccounts.first { $0.id == id }
    }

    /// The accounts, then any fixture account not among them: what fixture screens group by.
    public var allAccounts: [Account] {
        accounts + fixtureAccounts.filter { fixture in !accounts.contains { $0.id == fixture.id } }
    }

    /// Replaces the mail the store holds; fixture calendars, subscriptions, outbox and agents stay.
    public func apply(_ snapshot: MailSnapshot) {
        accounts = snapshot.accounts
        mailboxes = snapshot.mailboxes
        threads = snapshot.threads
        messages = snapshot.messages
        bodies = []
        bodiedMessageIDs = snapshot.bodiedMessageIDs
        attachments = snapshot.attachments
        snoozes = snapshot.snoozes
        failedActions = snapshot.failedActions
        remoteContentSenders = snapshot.remoteContentSenders
        originalColoursSenders = snapshot.originalColoursSenders
        stalledSends = snapshot.stalledSends
    }

    /// "Always for" a sender, or "Undo" (DM6). With a store open it is written there, and the next
    /// snapshot brings it here, as the allow list does; in fixture mode there is no store, so it is
    /// kept in memory.
    public func setOriginalColours(_ original: Bool, for address: String) {
        if let syncController {
            syncController.setOriginalColours(original, for: address)
        } else if original {
            originalColoursSenders.insert(address.lowercased())
        } else {
            originalColoursSenders.remove(address.lowercased())
        }
    }

    /// The message's body: from the fixtures, or in store mode read from the store once the
    /// snapshot says it is there, so a view showing it updates when it arrives.
    public func body(of id: Message.ID) -> MessageBody? {
        guard let bodyReader else { return bodies.first { $0.messageID == id } }
        return bodiedMessageIDs.contains(id) ? bodyReader(id) : nil
    }

    /// Whether a missing body is on its way (store mode) rather than simply absent (fixtures).
    var loadsBodies: Bool { bodyLoader != nil }

    public func requestBody(_ id: Message.ID) {
        bodyLoader?(id)
    }

    /// The mailboxes behind the Mail view on screen, for "Resync This Mailbox". Empty in fixture
    /// mode and for views that are not mailboxes (Today, Flagged, Snoozed).
    public var mailboxesToResync: [Mailbox.ID] {
        guard syncController != nil, case .mail(let selection) = navigator.screen else { return [] }
        let role: Mailbox.Role
        var account: Account.ID?
        switch selection {
        case .allInboxes: role = .inbox
        case .account(let id): (role, account) = (.inbox, id)
        case .drafts: role = .drafts
        case .sent: role = .sent
        case .folder(let id): return mailboxes.contains { $0.id == id } ? [id] : []
        case .today, .flagged, .snoozed: return []
        }
        return mailboxes.filter { $0.role == role && (account == nil || $0.accountID == account) }.map(\.id)
    }

    public func resyncCurrentMailbox() async {
        await syncController?.resync(mailboxesToResync)
    }

    func mailboxIDs(role: Mailbox.Role) -> Set<Mailbox.ID> {
        Set(mailboxes.filter { $0.role == role }.map(\.id))
    }

    func eventCalendar(_ id: EventCalendar.ID) -> EventCalendar? {
        calendars.first { $0.id == id }
    }
}
