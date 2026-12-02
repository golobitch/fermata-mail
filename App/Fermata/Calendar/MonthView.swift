import FermataCore
import FermataScreens
import SwiftUI

/// Month view, a stub in phase 0: day numbers with up to two event titles each.
struct MonthView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let calendar = model.calendar
        let month = model.calendarNavigation.range(calendar)
        let first = calendar.dateInterval(of: .weekOfYear, for: month.start)!.start
        let lastDay = calendar.date(byAdding: .day, value: -1, to: month.end)!
        let last = calendar.dateInterval(of: .weekOfYear, for: lastDay)!.end
        let days = WeekLayout.columns(for: DateInterval(start: first, end: last), model: model)
        let columns = Array(repeating: GridItem(.flexible(), spacing: 0), count: 7)
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                ForEach(["Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun"], id: \.self) { name in
                    Text(name).font(.system(size: 12)).foregroundStyle(Theme.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading).padding(8)
                }
            }
            Rectangle().fill(Theme.hairline).frame(height: 1)
            LazyVGrid(columns: columns, spacing: 0) {
                ForEach(Array(days.enumerated()), id: \.offset) { _, day in
                    let titles = day.allDayTitles + day.events.map(\.title)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(AppFormat.format(day.date, "d", calendar))
                            .font(.system(size: 13, weight: day.isToday ? .bold : .regular))
                            .foregroundStyle(day.isToday ? Theme.accent : month.contains(day.date) ? Theme.text : Theme.secondary)
                        ForEach(titles.prefix(2), id: \.self) { title in
                            Text(title).font(.system(size: 11)).lineLimit(1)
                        }
                        if titles.count > 2 {
                            Text("+\(titles.count - 2) more").font(.system(size: 11)).foregroundStyle(Theme.secondary)
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(6)
                    .frame(maxWidth: .infinity, minHeight: 110, alignment: .topLeading)
                    .border(Color(hex: "#E9E9ED"), width: 0.5)
                }
            }
            Spacer(minLength: 0)
        }
    }
}
