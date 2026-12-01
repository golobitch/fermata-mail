import FermataCore
import FermataFixtures
import Foundation
import Observation

/// Everything on screen in phase 0: in-memory copies of the fixture set, plus navigation.
/// Phase 1 replaces the arrays with store observation.
@Observable final class AppModel {
    let now: Date
    /// Gregorian, Monday first, the fixture zone, British English. Every date label uses it.
    let calendar: Calendar
    let screens: ScreenFixtures

    var accounts: [Account] { didSet { listRevision += 1 } }
    var mailboxes: [Mailbox] { didSet { listRevision += 1 } }
    var threads: [MailThread]
    var messages: [Message] { didSet { listRevision += 1 } }
    var bodies: [MessageBody]
    var attachments: [Attachment] { didSet { listRevision += 1 } }
    var snoozes: [Snooze] { didSet { listRevision += 1 } }
    var calendars: [EventCalendar]
    var events: [Event] { didSet { listRevision += 1 } }
    var attendees: [Attendee]
    var suggestions: [Suggestion] { didSet { listRevision += 1 } }
    var outbox: [OutboxAction]
    var syncStates: [SyncState]
    var subscriptions: [ListSubscription]
    var senderRules: [SenderRule]
    var agentClients: [AgentClient]
    var agentActivity: [AgentActivity]
    var agentServerOn = true
    /// Bumped whenever anything the message list draws from changes (MessageListCache).
    private(set) var listRevision = 0
    /// The day, week or month the Calendar screen shows.
    var calendarNavigation: CalendarNavigation

    let navigator = Navigator()

    /// `syntheticMessageCount` extra messages go into the first account's inbox (the 100,000-row check).
    init(fixtures: FixtureSet, syntheticMessageCount: Int = 0) {
        var calendar = Calendar(identifier: .gregorian)
        calendar.firstWeekday = 2
        calendar.timeZone = fixtures.timeZone
        calendar.locale = Locale(identifier: "en_GB")
        self.calendar = calendar
        now = fixtures.now
        screens = fixtures.screens
        accounts = fixtures.accounts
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
        calendarNavigation = CalendarNavigation(anchor: fixtures.now)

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

    func account(_ id: Account.ID?) -> Account? {
        accounts.first { $0.id == id }
    }

    func mailboxIDs(role: Mailbox.Role) -> Set<Mailbox.ID> {
        Set(mailboxes.filter { $0.role == role }.map(\.id))
    }

    func eventCalendar(_ id: EventCalendar.ID) -> EventCalendar? {
        calendars.first { $0.id == id }
    }
}
