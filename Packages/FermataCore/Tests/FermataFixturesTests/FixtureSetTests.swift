import FermataCore
import FermataFixtures
import Foundation
import Testing

struct FixtureSetTests {
    let fixtures: FixtureSet
    let calendar: Calendar

    init() throws {
        fixtures = try FixtureSet.load()
        var calendar = Calendar(identifier: .gregorian)
        calendar.firstWeekday = 2
        calendar.timeZone = fixtures.timeZone
        self.calendar = calendar
    }

    private func date(_ iso: String) -> Date {
        ISO8601DateFormatter().date(from: iso)!
    }

    private func messages(in role: Mailbox.Role) -> [Message] {
        let ids = Set(fixtures.mailboxes.filter { $0.role == role }.map(\.id))
        return fixtures.messages.filter { !ids.isDisjoint(with: $0.mailboxIDs) }
    }

    @Test func loadsWithoutError() throws {
        _ = try FixtureSet.load()
    }

    @Test func nowIsTheMockNow() {
        #expect(fixtures.now == date("2026-11-30T09:50:00+01:00"))
        #expect(fixtures.timeZone.identifier == "Europe/Ljubljana")
    }

    @Test func countsMatchTheMock() {
        let week = DateInterval(start: date("2026-11-30T00:00:00+01:00"), end: date("2026-12-07T00:00:00+01:00"))
        let weekEvents = fixtures.events.filter { $0.start >= week.start && $0.start < week.end }
        #expect(fixtures.accounts.count == 3)
        #expect(messages(in: .inbox).count == 8)
        #expect(messages(in: .drafts).count == 2)
        #expect(fixtures.calendars.count == 6)
        #expect(weekEvents.count == 20)
        #expect(weekEvents.filter(\.isAllDay).count == 1)
        #expect(fixtures.suggestions.count == 3)
        #expect(fixtures.subscriptions.count == 10)
        #expect(fixtures.senderRules.count == 1)
        #expect(fixtures.agentClients.count == 2)
        #expect(fixtures.agentActivity.count == 8)
        #expect(fixtures.outbox.filter { $0.needsApproval && $0.approvedAt == nil }.count == 3)
    }

    @Test func referencesResolve() {
        let accounts = Set(fixtures.accounts.map(\.id))
        let mailboxes = Set(fixtures.mailboxes.map(\.id))
        let threads = Set(fixtures.threads.map(\.id))
        let messages = Set(fixtures.messages.map(\.id))
        let calendars = Set(fixtures.calendars.map(\.id))
        let events = Set(fixtures.events.map(\.id))
        let clients = Set(fixtures.agentClients.map(\.id))
        let actions = Set(fixtures.outbox.map(\.id))
        let subscriptions = Set(fixtures.subscriptions.map(\.id))

        for mailbox in fixtures.mailboxes { #expect(accounts.contains(mailbox.accountID)) }
        for thread in fixtures.threads { #expect(accounts.contains(thread.accountID)) }
        for message in fixtures.messages {
            #expect(accounts.contains(message.accountID))
            #expect(threads.contains(message.threadID))
            #expect(message.mailboxIDs.allSatisfy(mailboxes.contains))
        }
        // Two messages are archived, in no mailbox, so no list or count in the mock changes: a plain
        // email and a newsletter for dark mode, which `-message` opens for the snapshots (DM5).
        let archived = fixtures.messages.filter(\.mailboxIDs.isEmpty)
        #expect(archived.map(\.subject) == ["Re: Climbing on Sunday", "Issue 18: Winter tides"])
        for body in fixtures.bodies { #expect(messages.contains(body.messageID)) }
        for attachment in fixtures.attachments { #expect(messages.contains(attachment.messageID)) }
        for calendar in fixtures.calendars {
            if let accountID = calendar.accountID { #expect(accounts.contains(accountID)) }
        }
        for event in fixtures.events {
            #expect(calendars.contains(event.calendarID))
            if let source = event.sourceMessageID { #expect(messages.contains(source)) }
        }
        for attendee in fixtures.attendees { #expect(events.contains(attendee.eventID)) }
        for suggestion in fixtures.suggestions { #expect(messages.contains(suggestion.messageID)) }
        for subscription in fixtures.subscriptions { #expect(accounts.contains(subscription.accountID)) }
        for rule in fixtures.senderRules {
            if let accountID = rule.accountID { #expect(accounts.contains(accountID)) }
        }
        for activity in fixtures.agentActivity {
            #expect(clients.contains(activity.clientID))
            if let accountID = activity.accountID { #expect(accounts.contains(accountID)) }
            if let actionID = activity.outboxActionID { #expect(actions.contains(actionID)) }
        }
        for action in fixtures.outbox {
            #expect(accounts.contains(action.accountID))
            if case .agent(let clientID) = action.origin { #expect(clients.contains(clientID)) }
            switch action.kind {
            case .send(let draftID): #expect(messages.contains(draftID))
            case .upsertEvent(_, let calendarID): #expect(calendars.contains(calendarID))
            case .archive: break  // the stated exception: 14 messages the fixture set does not hold
            default: Issue.record("unexpected outbox kind in fixtures: \(action.kind)")
            }
        }
        let screens = fixtures.screens
        #expect(messages.contains(screens.composeDraftID))
        for note in screens.inviteNotes { #expect(events.contains(note.eventID)) }
        for note in screens.approvalNotes { #expect(actions.contains(note.actionID)) }
        for id in screens.sweepPreselected { #expect(subscriptions.contains(id)) }
        #expect(screens.offeredSlotsPreselected.allSatisfy(screens.offeredSlots.indices.contains))
    }

    @Test func noRealAddresses() {
        var addresses = fixtures.accounts.map(\.address) + fixtures.subscriptions.map(\.senderAddress)
        for message in fixtures.messages {
            addresses += ([message.from] + message.to + message.cc).map(\.address)
        }
        addresses += fixtures.attendees.map(\.person.address)
        // Both are top-level names kept for examples and tests (RFC 2606); the dark mode emails
        // use example.test, as the body fixtures do.
        for address in addresses { #expect(address.hasSuffix(".example") || address.hasSuffix("example.test"), "\(address)") }
    }

    @Test func syntheticMailIsDeterministic() {
        let accountID = UUID(), mailboxID = UUID(), threadID = UUID()
        let first = SyntheticMail.messages(count: 1000, accountID: accountID, mailboxID: mailboxID, threadID: threadID, endingAt: fixtures.now)
        let second = SyntheticMail.messages(count: 1000, accountID: accountID, mailboxID: mailboxID, threadID: threadID, endingAt: fixtures.now)
        #expect(first == second)
        #expect(Set(first.map(\.id)).count == 1000)
        #expect(first[0].subject == "")
        #expect(first[1].subject.count == 200)
        #expect(first[2].from.name == nil)
    }
}
