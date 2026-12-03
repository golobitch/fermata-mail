import FermataCore
import FermataScreens
import SwiftUI

/// The time grid shared by the week and day views (Calendar.dc.html, main): 1 pt per minute
/// over 24 hours, opening scrolled to 08:00.
struct TimeGrid: View {
    @Environment(AppModel.self) private var model
    @Environment(\.colorScheme) private var colorScheme
    let columns: [DayColumn]

    private static let gutter: CGFloat = 52

    var body: some View {
        VStack(spacing: 0) {
            dayHeader
            Rectangle().fill(Theme.hairline).frame(height: 1)
            ScrollViewReader { proxy in
                ScrollView(.vertical) {
                    HStack(alignment: .top, spacing: 0) {
                        hourLabels
                        ForEach(Array(columns.enumerated()), id: \.offset) { _, column in
                            dayColumn(column)
                        }
                    }
                    .frame(height: 24 * 60)
                }
                .onAppear { DispatchQueue.main.async { proxy.scrollTo(8, anchor: .top) } }
            }
        }
    }

    private var dayHeader: some View {
        HStack(alignment: .top, spacing: 0) {
            Color.clear.frame(width: Self.gutter, height: 84)
            ForEach(Array(columns.enumerated()), id: \.offset) { _, column in
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 6) {
                        Text(AppFormat.weekday(column.date, model.calendar)).font(.system(size: 12)).foregroundStyle(Theme.secondary)
                        Text(AppFormat.format(column.date, "d", model.calendar))
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(column.isToday ? Theme.onAccent : Theme.text)
                            .frame(minWidth: 26, minHeight: 26)
                            .background(column.isToday ? Theme.accent : .clear, in: Capsule())
                    }
                    ForEach(Array(column.allDay.enumerated()), id: \.offset) { _, item in
                        let tint = Theme.eventTint(item.colorHex, in: Appearance(colorScheme))
                        Text(item.title)
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(tint.text)
                            .lineLimit(1)
                            .padding(.horizontal, 6)
                            .frame(maxWidth: .infinity, minHeight: 20, alignment: .leading)
                            .background(tint.background, in: RoundedRectangle(cornerRadius: 5))
                    }
                }
                .padding(.top, 8)
                .padding(.horizontal, 8)
                .frame(maxWidth: .infinity, alignment: .topLeading)
                .frame(height: 84, alignment: .top)
                .overlay(alignment: .leading) { Rectangle().fill(Theme.hourLine).frame(width: 1) }
            }
        }
    }

    /// One 60 pt row per hour, each with its hour as its scroll ID.
    private var hourLabels: some View {
        VStack(spacing: 0) {
            ForEach(0..<24, id: \.self) { hour in
                Text(String(format: "%02d:00", hour))
                    .font(.system(size: 11).monospacedDigit())
                    .foregroundStyle(Theme.secondary)
                    .padding(.trailing, 8)
                    .offset(y: -7)
                    .opacity(hour == 0 ? 0 : 1)
                    .frame(width: Self.gutter, height: 60, alignment: .topTrailing)
                    .id(hour)
            }
        }
    }

    private func dayColumn(_ column: DayColumn) -> some View {
        GeometryReader { proxy in
            ZStack(alignment: .topLeading) {
                (column.isWeekend ? Theme.weekend : .clear)
                ForEach(0..<24, id: \.self) { hour in
                    Rectangle().fill(Theme.hourLine).frame(height: 1).offset(y: CGFloat(hour * 60))
                }
                ForEach(column.events) { event in
                    let usable = proxy.size.width - 8
                    let width = usable / CGFloat(event.slot.columnCount)
                    let top = event.startMinute
                    let height = max(20, event.endMinute - event.startMinute - 2)
                    EventBlock(event: event, height: height, isSelected: model.navigator.selectedEventID == event.id)
                        .frame(width: max(0, width - (event.slot.columnCount > 1 ? 2 : 0)), height: height)
                        .offset(x: 2 + CGFloat(event.slot.column) * width, y: max(0, top) + 1)
                }
                if let now = column.nowOffset {
                    Rectangle().fill(Theme.nowLine).frame(height: 2).offset(y: now)
                        .accessibilityLabel("Now, \(AppFormat.time(model.now, model.calendar))")
                }
            }
        }
        .frame(maxWidth: .infinity)
        .overlay(alignment: .leading) { Rectangle().fill(Theme.hourLine).frame(width: 1) }
    }
}

/// One event block in the grid.
private struct EventBlock: View {
    @Environment(AppModel.self) private var model
    @Environment(\.colorScheme) private var colorScheme
    let event: PlacedEvent
    let height: CGFloat
    let isSelected: Bool

    var body: some View {
        Button {
            if event.style != .suggestion { model.navigator.selectedEventID = event.id }
        } label: {
            VStack(alignment: .leading, spacing: 0) {
                Text(event.title).font(.system(size: 11, weight: .semibold)).lineLimit(1)
                if height >= 40 {
                    Text(event.timeLabel).font(.system(size: 11)).lineLimit(1)
                }
            }
            .foregroundStyle(colours.text)
            .padding(.vertical, 3)
            .padding(.horizontal, 6)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(colours.background, in: RoundedRectangle(cornerRadius: 6))
            .overlay { border }
            .overlay {
                if isSelected {
                    RoundedRectangle(cornerRadius: 6).inset(by: -2).stroke(Theme.content, lineWidth: 2)
                    RoundedRectangle(cornerRadius: 8).inset(by: -4).stroke(Theme.accentText, lineWidth: 2)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private var colours: (background: Color, text: Color) {
        switch event.style {
        case .calendar(let hex): Theme.eventTint(hex, in: Appearance(colorScheme))
        // Hollow: the grid's own surface inside the dashed edge (DarkCalendar.dc.html).
        case .invite, .suggestion: (Theme.content, Theme.text)
        }
    }

    @ViewBuilder private var border: some View {
        switch event.style {
        case .invite:
            RoundedRectangle(cornerRadius: 6).strokeBorder(Theme.accentText, style: StrokeStyle(lineWidth: 1.5, dash: [4, 3]))
        case .suggestion:
            RoundedRectangle(cornerRadius: 6).strokeBorder(Theme.ring, style: StrokeStyle(lineWidth: 1, dash: [4, 3]))
        case .calendar:
            EmptyView()
        }
    }
}

/// Week view: seven columns of the time grid.
struct WeekView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        TimeGrid(columns: WeekLayout.columns(for: model.calendarNavigation.range(model.calendar), model: model))
    }
}
