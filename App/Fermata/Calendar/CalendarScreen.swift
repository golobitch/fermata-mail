import FermataCore
import FermataScreens
import SwiftUI

/// The Calendar screen: header, grid and inspector (Calendar.dc.html).
struct CalendarScreen: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        HStack(spacing: 0) {
            VStack(spacing: 0) {
                header
                Rectangle().fill(Theme.hairline).frame(height: 1)
                switch model.calendarNavigation.mode {
                case .week: WeekView()
                case .day: DayView()
                case .month: MonthView()
                }
            }
            .frame(minWidth: 560, maxWidth: .infinity)
            Rectangle().fill(Theme.hairline).frame(width: 1)
            Group {
                if let id = model.navigator.selectedEventID, let inspector = EventInspectorModel(eventID: id, model: model) {
                    EventInspector(inspector: inspector).id(id)
                } else {
                    Text("No event selected").font(Theme.body).foregroundStyle(Theme.secondary)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            .frame(width: 280)
            .frame(maxHeight: .infinity, alignment: .top)
            .background(Theme.rail)
        }
    }

    private var header: some View {
        @Bindable var model = model
        return HStack(spacing: 8) {
            OutlineButton(title: "Today") { model.calendarNavigation.goToToday(model.now) }
            Button { model.calendarNavigation.step(-1, model.calendar) } label: {
                Image(systemName: "chevron.left").font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.toolbarIcon)
                    .frame(width: 28, height: 28).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Previous")
            Button { model.calendarNavigation.step(1, model.calendar) } label: {
                Image(systemName: "chevron.right").font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.toolbarIcon)
                    .frame(width: 28, height: 28).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Next")
            Text(model.calendarNavigation.title(model.calendar))
                .font(.system(size: 17, weight: .bold))
                .lineLimit(1)
                .padding(.leading, 4)
            Spacer()
            HStack(spacing: 2) {
                ForEach(CalendarViewMode.allCases, id: \.self) { mode in
                    let isOn = model.calendarNavigation.mode == mode
                    Button { model.calendarNavigation.switchMode(mode, model.calendar) } label: {
                        Text(mode.title)
                            .font(.system(size: 13, weight: isOn ? .semibold : .regular))
                            .foregroundStyle(Theme.text)
                            .padding(.horizontal, 12)
                            .frame(height: 24)
                            .background {
                                if isOn { RoundedRectangle(cornerRadius: 6).fill(Theme.segmentPill).shadow(color: Theme.segmentShadow, radius: 1, y: 1) }
                            }
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(2)
            .background(Theme.sidebar, in: RoundedRectangle(cornerRadius: 8))
        }
        .padding(.horizontal, 16)
        .frame(height: Theme.headerHeight)
    }
}
