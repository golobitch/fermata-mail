import FermataCore
import Foundation

/// What the reading pane shows for the open message's thread (spec section 15; plan, call 10).
public nonisolated enum SummaryCardState: Equatable, Sendable {
    /// 200 unquoted words or fewer: no control.
    case absent
    /// "Summarise".
    case ready
    /// "Summarising 6 messages on this Mac…" in the card's place.
    case working(messageCount: Int)
    /// The card; the control reads "Hide summary".
    case shown(SummaryCard)
    /// Kept and hidden: "Summarise" shows it again without the model (Q5).
    case hidden
    /// One line in place of the card, and nothing else.
    case cannot(String)
}

/// The card: a header, up to three labelled parts as plain text, and the fixed footer.
public nonisolated struct SummaryCard: Equatable, Sendable {
    public struct Row: Equatable, Sendable {
        public let label: String
        public let text: String

        public init(label: String, text: String) {
            self.label = label
            self.text = text
        }
    }

    /// "Summary of 6 messages", or "Summary of 5 of 6 messages" when some text wasn't stored (Q3).
    public let header: String
    /// The parts the thread gave something for, in the spec's order.
    public let rows: [Row]
    public let footer: String
}

/// Every line of the control, the card and its one-line states, word for word from spec section
/// 15 and `MainSummary.dc.html`, for the device the model runs on (plan, call 12).
public nonisolated struct SummaryCardModel: Sendable {
    public let device: SummaryLines.Device

    public init(device: SummaryLines.Device) {
        self.device = device
    }

    /// The toolbar control.
    public var summarise: String { "Summarise" }
    public var hide: String { "Hide summary" }
    /// The Message menu's items, in title case as menu items are.
    public var menuSummarise: String { "Summarise" }
    public var menuHide: String { "Hide Summary" }

    /// The toolbar control and the Message menu's item for a thread (plan, call 10).
    public struct Control: Equatable, Sendable {
        public enum Action: Equatable, Sendable { case summarise, hide }
        public let action: Action
        public let title: String
        public let menuTitle: String
        /// Drawn pressed while the card shows, as the mock's `aria-pressed`.
        public let isPressed: Bool
        /// Off while a summary is being made: asking again would do nothing.
        public let isEnabled: Bool
    }

    /// The control for a thread in `state`: none at 200 unquoted words or fewer, "Hide summary"
    /// while the card shows, "Summarise" otherwise.
    public func control(for state: SummaryCardState) -> Control? {
        switch state {
        case .absent: nil
        case .shown: Control(action: .hide, title: hide, menuTitle: menuHide, isPressed: true, isEnabled: true)
        case .working: Control(action: .summarise, title: summarise, menuTitle: menuSummarise, isPressed: false, isEnabled: false)
        case .ready, .hidden, .cannot:
            Control(action: .summarise, title: summarise, menuTitle: menuSummarise, isPressed: false, isEnabled: true)
        }
    }

    /// "Summarising 6 messages on this Mac…"
    public func working(_ messageCount: Int) -> String {
        "Summarising \(Self.messages(messageCount)) on this \(device.name)…"
    }

    /// The card's last line. The mock says "the messages below"; the pane shows one message, so
    /// this keeps the spec's "the messages are the record" (plan, call 10).
    public var footer: String {
        "Written by the model on this \(device.name). Nothing left the \(device.name). A summary can be wrong; the messages are the record."
    }

    /// The card for the parts, which covered `covering` of the thread's `of` messages.
    public func card(_ parts: SummaryParts, covering: Int, of total: Int) -> SummaryCard {
        let header = covering < total ? "Summary of \(covering) of \(Self.messages(total))" : "Summary of \(Self.messages(covering))"
        let rows = [("Where it stands", parts.whereItStands), ("Decided", parts.decided), ("Asked of you", parts.askedOfYou)]
            .compactMap { label, text in text.map { SummaryCard.Row(label: label, text: $0) } }
        return SummaryCard(header: header, rows: rows, footer: footer)
    }

    /// The one line shown when a summary can't be made.
    public func line(for decline: SummaryDecline) -> String {
        SummaryLines.line(for: decline, on: device)
    }

    private static func messages(_ count: Int) -> String {
        count == 1 ? "1 message" : "\(count) messages"
    }
}
