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

    var accounts: [Account]
    var mailboxes: [Mailbox]
    var threads: [MailThread]
    var messages: [Message]
    var bodies: [MessageBody]
    var attachments: [Attachment]
    var calendars: [EventCalendar]
    var events: [Event]
    var attendees: [Attendee]
    var suggestions: [Suggestion]
    var outbox: [OutboxAction]
    var syncStates: [SyncState]
    var subscriptions: [ListSubscription]
    var senderRules: [SenderRule]
    var agentClients: [AgentClient]
    var agentActivity: [AgentActivity]
    var agentServerOn = true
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
