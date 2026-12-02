import Foundation

public nonisolated enum CalendarViewMode: CaseIterable, Hashable, Sendable {
    case day, week, month

    public var title: String {
        switch self {
        case .day: "Day"
        case .week: "Week"
        case .month: "Month"
        }
    }
}

/// Which day, week or month the Calendar screen shows.
public struct CalendarNavigation: Equatable {
    public var mode: CalendarViewMode = .week
    /// Any instant inside the range shown.
    public var anchor: Date

    public func range(_ calendar: Calendar) -> DateInterval {
        switch mode {
        case .day:
            let start = calendar.startOfDay(for: anchor)
            return DateInterval(start: start, end: calendar.date(byAdding: .day, value: 1, to: start)!)
        case .week:
            return calendar.dateInterval(of: .weekOfYear, for: anchor)!
        case .month:
            return calendar.dateInterval(of: .month, for: anchor)!
        }
    }

    public func title(_ calendar: Calendar) -> String {
        switch mode {
        case .day:
            return AppFormat.format(anchor, "EEEE d MMMM yyyy", calendar)
        case .month:
            return AppFormat.format(anchor, "MMMM yyyy", calendar)
        case .week:
            let range = range(calendar)
            let first = range.start
            let last = calendar.date(byAdding: .day, value: -1, to: range.end)!
            let sameYear = calendar.component(.year, from: first) == calendar.component(.year, from: last)
            let sameMonth = sameYear && calendar.component(.month, from: first) == calendar.component(.month, from: last)
            let end = AppFormat.format(last, "d MMM yyyy", calendar)
            if sameMonth { return "\(AppFormat.format(first, "d", calendar)) – \(end)" }
            if sameYear { return "\(AppFormat.format(first, "d MMM", calendar)) – \(end)" }
            return "\(AppFormat.format(first, "d MMM yyyy", calendar)) – \(end)"
        }
    }

    public mutating func step(_ direction: Int, _ calendar: Calendar) {
        switch mode {
        case .day: anchor = calendar.date(byAdding: .day, value: direction, to: anchor)!
        case .week: anchor = calendar.date(byAdding: .day, value: 7 * direction, to: anchor)!
        case .month: anchor = calendar.date(byAdding: .month, value: direction, to: anchor)!
        }
    }

    public mutating func goToToday(_ now: Date) {
        anchor = now
    }

    /// Leaving week mode keeps the week's Thursday, so a week belongs to the month that
    /// holds most of it (ISO 8601).
    public mutating func switchMode(_ newMode: CalendarViewMode, _ calendar: Calendar) {
        if mode == .week && newMode == .month { anchor = Self.thursday(of: anchor, calendar) }
        mode = newMode
    }

    static func thursday(of date: Date, _ calendar: Calendar) -> Date {
        let monday = calendar.dateInterval(of: .weekOfYear, for: date)!.start
        return calendar.date(byAdding: .day, value: 3, to: monday)!
    }
}

/// The small month in the calendar sidebar.
public struct MiniMonth {
    public struct Cell: Equatable {
        public let day: Int
        public let isInMonth: Bool
        public let isToday: Bool
        public let isInShownWeek: Bool
        public var date: Date = .distantPast

        public static func == (lhs: Cell, rhs: Cell) -> Bool {
            lhs.day == rhs.day && lhs.isInMonth == rhs.isInMonth && lhs.isToday == rhs.isToday
                && lhs.isInShownWeek == rhs.isInShownWeek
        }
    }

    public let title: String
    public let weekLabel: String
    public let cells: [Cell]

    public init(navigation: CalendarNavigation, today: Date, calendar: Calendar) {
        let shown = navigation.range(calendar)
        let monthDate = navigation.mode == .week ? CalendarNavigation.thursday(of: navigation.anchor, calendar) : navigation.anchor
        let month = calendar.dateInterval(of: .month, for: monthDate)!
        title = AppFormat.format(monthDate, "MMMM yyyy", calendar)
        var iso = Calendar(identifier: .iso8601)
        iso.timeZone = calendar.timeZone
        weekLabel = "Week \(iso.component(.weekOfYear, from: shown.start))"

        let firstWeek = calendar.dateInterval(of: .weekOfYear, for: month.start)!
        let lastDay = calendar.date(byAdding: .day, value: -1, to: month.end)!
        let lastWeek = calendar.dateInterval(of: .weekOfYear, for: lastDay)!
        var cells: [Cell] = []
        var day = firstWeek.start
        while day < lastWeek.end {
            cells.append(Cell(
                day: calendar.component(.day, from: day),
                isInMonth: month.contains(day) && day < month.end,
                isToday: calendar.isDate(day, inSameDayAs: today),
                isInShownWeek: navigation.mode != .month && day >= shown.start && day < shown.end,
                date: day))
            day = calendar.date(byAdding: .day, value: 1, to: day)!
        }
        self.cells = cells
    }
}
