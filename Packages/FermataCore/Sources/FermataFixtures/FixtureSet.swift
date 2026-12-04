import FermataCore
import Foundation

/// The mock's sample data (design/mock/*.dc.html), decoded from the JSON in Resources.
/// Phase 0 draws every screen from this set; phase 1 replaces it with the store.
public struct FixtureSet: Sendable {
    public enum LoadError: Error {
        case missingResource(String)
        case unknownTimeZone(String)
    }

    /// The mock's "now": Monday 30 November 2026, 09:50, Europe/Ljubljana.
    public let now: Date
    public let timeZone: TimeZone
    public let accounts: [Account]
    public let mailboxes: [Mailbox]
    public let threads: [MailThread]
    public let messages: [Message]
    public let bodies: [MessageBody]
    public let attachments: [Attachment]
    /// None in the mock; tests add their own.
    public let snoozes: [Snooze]
    public let calendars: [EventCalendar]
    public let events: [Event]
    public let attendees: [Attendee]
    public let suggestions: [Suggestion]
    public let outbox: [OutboxAction]
    /// The mock's two waiting sends, apart from `outbox`: only the launch screens that draw them
    /// add them, so every other screen stays as Main.dc.html has it.
    public let waitingSends: WaitingSends
    public let syncStates: [SyncState]
    public let subscriptions: [ListSubscription]
    public let senderRules: [SenderRule]
    public let agentClients: [AgentClient]
    public let agentActivity: [AgentActivity]
    public let screens: ScreenFixtures

    public static func load() throws -> FixtureSet {
        let accounts = try decode(AccountsFile.self, from: "accounts")
        let mail = try decode(MailFile.self, from: "mail")
        let calendar = try decode(CalendarFile.self, from: "calendar")
        let subscriptions = try decode(SubscriptionsFile.self, from: "subscriptions")
        let agents = try decode(AgentsFile.self, from: "agents")
        let screens = try decode(ScreensFile.self, from: "screens")
        let waitingSends = try decode(WaitingSends.self, from: "sends")
        guard let timeZone = TimeZone(identifier: screens.timeZoneID) else {
            throw LoadError.unknownTimeZone(screens.timeZoneID)
        }
        return FixtureSet(
            now: screens.now, timeZone: timeZone,
            accounts: accounts.accounts, mailboxes: accounts.mailboxes,
            // The summary threads (plan, call 14) are written in Swift, in SummaryFixtures, so the
            // proof's --fixtures and the screens read the same mail.
            threads: mail.threads + SummaryFixtures.threads, messages: mail.messages + SummaryFixtures.messages,
            bodies: mail.bodies + SummaryFixtures.bodies,
            attachments: mail.attachments, snoozes: [],
            calendars: calendar.calendars, events: calendar.events, attendees: calendar.attendees,
            suggestions: mail.suggestions, outbox: agents.outbox, waitingSends: waitingSends, syncStates: [],
            subscriptions: subscriptions.subscriptions, senderRules: subscriptions.senderRules,
            agentClients: agents.agentClients, agentActivity: agents.agentActivity,
            screens: screens.screens)
    }

    private static func decode<T: Decodable>(_ type: T.Type, from name: String) throws -> T {
        guard let url = Bundle.module.url(forResource: name, withExtension: "json") else {
            throw LoadError.missingResource("\(name).json")
        }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try decoder.decode(type, from: Data(contentsOf: url))
    }
}

extension FixtureSet {
    /// Send delay (Outbox.dc.html): a reply to Ana Novak counting down from 0:28 at the fixture
    /// instant, and a reply to Eva Petek that has been tried once. In fixture mode a draft is a
    /// message; these are in no mailbox, since a waiting send is no longer in Drafts. The reply's
    /// body is the text the Outbox's pane shows.
    public struct WaitingSends: Decodable, Sendable {
        public let outbox: [OutboxAction]
        public let drafts: [Message]
        public let bodies: [MessageBody]
    }
}

private struct AccountsFile: Decodable {
    let accounts: [Account]
    let mailboxes: [Mailbox]
}

private struct MailFile: Decodable {
    let threads: [MailThread]
    let messages: [Message]
    let bodies: [MessageBody]
    let attachments: [Attachment]
    let suggestions: [Suggestion]
}

private struct CalendarFile: Decodable {
    let calendars: [EventCalendar]
    let events: [Event]
    let attendees: [Attendee]
}

private struct SubscriptionsFile: Decodable {
    let subscriptions: [ListSubscription]
    let senderRules: [SenderRule]
}

private struct AgentsFile: Decodable {
    let agentClients: [AgentClient]
    let agentActivity: [AgentActivity]
    let outbox: [OutboxAction]
}

private struct ScreensFile: Decodable {
    let now: Date
    let timeZoneID: String
    let screens: ScreenFixtures
}
