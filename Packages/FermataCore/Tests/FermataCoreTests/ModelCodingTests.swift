import FermataCore
import Foundation
import Testing

struct ModelCodingTests {
    private static let start = Date(timeIntervalSince1970: 1_796_000_000)
    private static let draft = EventDraft(
        title: "Saturday hike", start: start, end: start.addingTimeInterval(4 * 3600),
        isAllDay: false, location: nil)

    private static let kinds: [OutboxAction.Kind] = [
        .send(draftID: UUID()),
        .archive(messageIDs: [UUID(), UUID()]),
        .delete(messageIDs: [UUID()]),
        .flag(messageIDs: [UUID()], isFlagged: true),
        .snooze(messageIDs: [UUID()], until: start),
        .rsvp(eventID: UUID(), response: .tentative),
        .upsertEvent(draft, calendarID: UUID()),
        .unsubscribe(subscriptionIDs: [UUID()], alsoArchive: true),
    ]

    @Test func outboxActionRoundTripsEveryKindAndOrigin() throws {
        let origins: [OutboxAction.Origin] = [.user, .agent(clientID: UUID())]
        let states: [OutboxAction.State] = [.queued, .running, .done, .failed(reason: "timeout")]
        for kind in Self.kinds {
            for origin in origins {
                for state in states {
                    let action = OutboxAction(
                        id: UUID(), accountID: UUID(), kind: kind, origin: origin,
                        needsApproval: true, approvedAt: nil, state: state,
                        createdAt: Self.start, modifiedAt: Self.start)
                    let decoded = try JSONDecoder().decode(
                        OutboxAction.self, from: JSONEncoder().encode(action))
                    #expect(decoded == action)
                }
            }
        }
    }

    @Test func newAccountHasAgentAccessOff() {
        let account = Account(
            id: UUID(), provider: .iCloud, serviceName: "iCloud", displayName: "Personal",
            address: "you@personal.example", colorHex: "#F09A1A",
            syncsMail: true, syncsCalendar: true)
        #expect(!account.agentRead)
        #expect(!account.agentQueue)
    }
}
