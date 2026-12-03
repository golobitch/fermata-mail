import Foundation

/// Where each column of a List only row sits (MainCompact.dc.html): an 8 pt unread dot, From
/// 190, Subject the rest, Account 118, Date 62, 12 apart, inset 10 on the left and 12 on the
/// right. The column headings and the rows both read it, so they line up.
public nonisolated struct OneLineColumns: Equatable, Sendable {
    /// A column's left edge and width, in the row's coordinates.
    public nonisolated struct Span: Equatable, Sendable {
        public var x: CGFloat
        public var width: CGFloat
        public var maxX: CGFloat { x + width }

        public init(x: CGFloat, width: CGFloat) {
            self.x = x
            self.width = width
        }
    }

    public let dot: Span
    public let from: Span
    public let subject: Span
    public let account: Span
    public let date: Span

    static let gap: CGFloat = 12

    /// `width` is the row's: the list less its 8 pt inset on each side.
    public init(width: CGFloat) {
        let gap = Self.gap
        dot = Span(x: 10, width: 8)
        from = Span(x: dot.maxX + gap, width: 190)
        date = Span(x: width - 12 - 62, width: 62)
        account = Span(x: date.x - gap - 118, width: 118)
        let subjectX = from.maxX + gap
        subject = Span(x: subjectX, width: max(0, account.x - gap - subjectX))
    }

    /// What the Subject column holds, 8 apart: the subject at its own width but no more than
    /// 60 % of the column, the start of the body in the space left, and the chips (date, then
    /// attachment) at the column's end. When space runs short the chips keep their width and
    /// the body text gives way first, then the subject.
    public nonisolated struct SubjectParts: Equatable, Sendable {
        public let subject: Span
        public let snippet: Span
        public let chips: [Span]
    }

    public static func subjectParts(in column: Span, subjectWidth: CGFloat, chipWidths: [CGFloat]) -> SubjectParts {
        let gap: CGFloat = 8
        var right = column.maxX
        var chips: [Span] = []
        for width in chipWidths.reversed() {
            let x = max(column.x, right - width)
            chips.insert(Span(x: x, width: max(0, right - x)), at: 0)
            right = x - gap
        }
        let subject = Span(x: column.x, width: max(0, min(subjectWidth, column.width * 0.6, right - column.x)))
        let snippetX = subject.maxX + gap
        return SubjectParts(subject: subject, snippet: Span(x: snippetX, width: max(0, right - snippetX)), chips: chips)
    }
}
