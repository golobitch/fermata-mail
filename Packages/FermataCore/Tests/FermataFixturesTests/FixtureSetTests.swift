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
        // email and a newsletter for dark mode, which `-message` opens for the snapshots (DM5). The
        // summary threads' mail is archived or in Sent too (summaryThreadsAreInTheSet).
        let summaryMail = Set(SummaryFixtures.messages.map(\.id))
        let archived = fixtures.messages.filter { $0.mailboxIDs.isEmpty && !summaryMail.contains($0.id) }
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

    /// Send delay: the mock's two waiting sends (Outbox.dc.html), kept apart from `outbox`. One
    /// counts down from 0:28 at the fixture instant; the other has been tried once. Their drafts
    /// are in no mailbox, so adding them changes no list or count.
    @Test func waitingSendsMatchTheMock() throws {
        let sends = fixtures.waitingSends
        let accounts = Set(fixtures.accounts.map(\.id)), threads = Set(fixtures.threads.map(\.id))
        let reply = try #require(sends.outbox.first), invoice = try #require(sends.outbox.last)

        #expect(sends.outbox.count == 2 && sends.drafts.count == 2)
        #expect(reply.notBefore == fixtures.now.addingTimeInterval(28))
        #expect(reply.state == .queued && reply.attempts == 0)
        #expect(invoice.state == .queued && invoice.attempts == 1, "tried once: trying again")
        #expect(sends.outbox.map(\.accountID) == [fixtureAccount(1), fixtureAccount(3)], "Work, then Side project")
        for (send, draft) in zip(sends.outbox, sends.drafts) {
            #expect(send.kind == .send(draftID: draft.id))
            #expect(send.origin == .user && !send.needsApproval)
            #expect(draft.accountID == send.accountID)
            #expect(draft.mailboxIDs.isEmpty, "on its way out, not in Drafts")
            #expect(accounts.contains(draft.accountID) && threads.contains(draft.threadID))
        }
        #expect(sends.drafts.map(\.subject) == ["Re: Q1 roadmap review", "Re: Invoice 2026-118"])
        #expect(sends.drafts.map { $0.to.map(\.name) } == [["Ana Novak"], ["Eva Petek"]])
        #expect(sends.drafts.map(\.snippet) == ["Thursday at 14:00 clashes with my 1:1 with Luka. Any of these would work…",
                                                "Paid today. Thanks for sending it early."])
        #expect(Set(sends.outbox.map(\.id)).isDisjoint(with: fixtures.outbox.map(\.id)))
        #expect(Set(sends.drafts.map(\.id)).isDisjoint(with: fixtures.messages.map(\.id)))

        // The Outbox's pane shows the reply's text, as the mock does.
        let body = try #require(sends.bodies.first)
        #expect(sends.bodies.count == 1)
        #expect(reply.kind == .send(draftID: body.messageID), "the reply's draft")
        #expect(body.plainText == "Hi Ana,\n\nThursday at 14:00 clashes with my 1:1 with Luka. Any of these would work for both of us:"
                    + "\n\n- Thu 3 Dec 15:00 – 16:00\n- Fri 4 Dec 10:00 – 11:00\n- Mon 7 Dec 14:00 – 15:00"
                    + "\n\nI’ll bring my top three and rough sizes either way.\n\nThanks")
        // Compose's free-times block: one list item per offered slot, day then time, en dash.
        let html = try #require(body.sanitizedHTML)
        #expect(html.contains("<ul><li>Thu 3 Dec 15:00 – 16:00</li><li>Fri 4 Dec 10:00 – 11:00</li><li>Mon 7 Dec 14:00 – 15:00</li></ul>"))
        #expect(Set(sends.bodies.map(\.id)).isDisjoint(with: fixtures.bodies.map(\.id)))
    }

    private func fixtureAccount(_ number: Int) -> UUID {
        UUID(uuidString: String(format: "00000001-0000-0000-0000-%012d", number))!
    }

    /// Summaries (plan, call 14): the Pricing page copy thread has the mock's six messages
    /// (`MainSummary.dc.html`), and the summary threads are in the set. Their mail is in Sent, or
    /// archived when it isn't yours, so the inbox keeps the mock's eight rows.
    @Test func summaryThreadsAreInTheSet() throws {
        let pricing = fixtures.messages.filter { $0.threadID == SummaryFixtures.pricingThread }
        #expect(pricing.count == 6)
        let threads = Set(fixtures.threads.map(\.id))
        for thread in SummaryFixtures.threads { #expect(threads.contains(thread.id), "\(thread.subject)") }

        let summaryMail = Set(SummaryFixtures.messages.map(\.id))
        let sent = Set(fixtures.mailboxes.filter { $0.role == .sent }.map(\.id))
        let added = fixtures.messages.filter { summaryMail.contains($0.id) }
        #expect(added.count == SummaryFixtures.messages.count)
        for message in added {
            if message.from.address == "you@work.example" {
                #expect(!sent.isDisjoint(with: message.mailboxIDs), "\(message.subject): in Sent")
            } else {
                #expect(message.mailboxIDs.isEmpty, "\(message.subject): archived")
            }
        }
        let withBodies = Set(fixtures.bodies.map(\.messageID))
        #expect(pricing.allSatisfy { withBodies.contains($0.id) }, "every message of the thread has its text")
    }

    @Test func noRealAddresses() {
        var addresses = fixtures.accounts.map(\.address) + fixtures.subscriptions.map(\.senderAddress)
        for message in fixtures.messages + fixtures.waitingSends.drafts {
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
