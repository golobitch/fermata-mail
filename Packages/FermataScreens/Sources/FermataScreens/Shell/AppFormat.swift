import Foundation

/// Every user-visible date string goes through here, so labels never depend on the host's
/// zone or locale (RF0-1): the calendar passed in carries both.
public enum AppFormat {
    public static func time(_ date: Date, _ calendar: Calendar) -> String {
        format(date, "HH:mm", calendar)
    }

    /// "14:00 – 15:00", with a spaced en dash.
    public static func timeRange(_ start: Date, _ end: Date, _ calendar: Calendar) -> String {
        "\(time(start, calendar)) – \(time(end, calendar))"
    }

    /// "Thu 3 Dec"
    public static func shortDay(_ date: Date, _ calendar: Calendar) -> String {
        format(date, "EEE d MMM", calendar)
    }

    /// "Thursday 3 December"
    static func longDay(_ date: Date, _ calendar: Calendar) -> String {
        format(date, "EEEE d MMMM", calendar)
    }

    /// "Thu", the short weekday.
    public static func weekday(_ date: Date, _ calendar: Calendar) -> String {
        format(date, "EEE", calendar)
    }

    /// Any other pattern, in the calendar's zone and locale.
    public static func format(_ date: Date, _ pattern: String, _ calendar: Calendar) -> String {
        formatter(pattern, calendar).string(from: date)
    }

    /// "just now" (under a minute), "3 min ago" (under an hour), "08:12" (earlier today),
    /// "Yesterday", else the short day.
    public static func relative(_ date: Date, now: Date, _ calendar: Calendar) -> String {
        let seconds = now.timeIntervalSince(date)
        if seconds >= 0 && seconds < 60 { return "just now" }
        if seconds >= 60 && seconds < 3600 { return "\(Int(seconds / 60)) min ago" }
        if calendar.isDate(date, inSameDayAs: now) { return time(date, calendar) }
        if let yesterday = calendar.date(byAdding: .day, value: -1, to: now),
            calendar.isDate(date, inSameDayAs: yesterday)
        {
            return "Yesterday"
        }
        return shortDay(date, calendar)
    }

    /// "1 h 10 min", "25 min", "2 h".
    static func countdown(from start: Date, to end: Date) -> String {
        let minutes = max(0, Int(end.timeIntervalSince(start) / 60))
        let hours = minutes / 60
        let rest = minutes % 60
        switch (hours, rest) {
        case (0, _): return "\(rest) min"
        case (_, 0): return "\(hours) h"
        default: return "\(hours) h \(rest) min"
        }
    }

    private static var formatters: [String: DateFormatter] = [:]

    private static func formatter(_ pattern: String, _ calendar: Calendar) -> DateFormatter {
        let key = "\(pattern)|\(calendar.timeZone.identifier)|\(calendar.locale?.identifier ?? "")"
        if let cached = formatters[key] { return cached }
        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.locale = calendar.locale ?? Locale(identifier: "en_GB")
        formatter.dateFormat = pattern
        formatters[key] = formatter
        return formatter
    }
}
