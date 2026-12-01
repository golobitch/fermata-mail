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
        .upsertEvent(event: draft, calendarID: UUID()),
        .unsubscribe(subscriptionIDs: [UUID()], alsoArchive: true),
        .markRead(messageIDs: [UUID()], isRead: false),
        .move(messageIDs: [UUID()], toMailboxID: UUID()),
        .saveDraft(draftID: UUID()),
        .deleteDraft(messageIDHeader: "<d1@example.test>"),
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

    /// Stored outbox rows must have named keys (task 1.0a): the queued event is "event", not "_0".
    @Test func upsertEventEncodesNamedKeys() throws {
        let action = OutboxAction(
            id: UUID(), accountID: UUID(), kind: .upsertEvent(event: Self.draft, calendarID: UUID()), origin: .user,
            needsApproval: false, approvedAt: nil, state: .queued, createdAt: Self.start, modifiedAt: Self.start)
        let data = try JSONEncoder().encode(action)
        let object = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        let kind = try #require(object["kind"] as? [String: Any])
        let payload = try #require(kind["upsertEvent"] as? [String: Any])
        #expect(payload.keys.sorted() == ["calendarID", "event"])
        #expect(try JSONDecoder().decode(OutboxAction.self, from: data) == action)
    }

    /// Snoozes are Fermata-only state keyed by the Message-ID header (task 1.0b).
    @Test func snoozeRoundTrips() throws {
        let snooze = Snooze(
            id: UUID(), accountID: UUID(), messageIDHeader: "<one@example.test>",
            until: Self.start.addingTimeInterval(3600), modifiedAt: Self.start)
        #expect(try JSONDecoder().decode(Snooze.self, from: JSONEncoder().encode(snooze)) == snooze)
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
