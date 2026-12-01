import Foundation

/// Display values the mock shows that no phase 0 model can produce yet. Each one is
/// deleted by the phase that computes it (named on the property).
public struct ScreenFixtures: Codable, Sendable {
    /// The "Re: Q1 roadmap review" draft that Compose opens in phase 0. Task 2.5 opens a blank one.
    public let composeDraftID: UUID
    /// The free-times block sits after this many body paragraphs.
    public let composeFreeTimesAfterParagraph: Int
    /// The four slots in Compose.dc.html. Task 5.7 computes free slots.
    public let offeredSlots: [DateInterval]
    public let offeredSlotsPreselected: [Int]
    /// Clash text per invitation. Task 5.3 computes clashes.
    public let inviteNotes: [InviteNote]
    /// What the agent was asked, per queued action. Task 7.8 decides how agents describe actions.
    public let approvalNotes: [ApprovalNote]
    /// The mock's pre-ticked senders. Whether to pre-tick at all is open (spec section 7).
    public let sweepPreselected: [UUID]
}

public struct InviteNote: Codable, Sendable {
    public let eventID: UUID
    public let clash: String
    public let proposedStart: Date
}

public struct ApprovalNote: Codable, Sendable {
    public let actionID: UUID
    public let request: String
    public let title: String?
    public let detail: String?
}
