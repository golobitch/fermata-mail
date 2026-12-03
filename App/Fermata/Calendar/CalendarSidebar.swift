import FermataCore
import FermataScreens
import SwiftUI

/// The Calendar-mode sidebar (Calendar.dc.html, nav): mini month and calendars by account,
/// "On this Mac" first.
struct CalendarSidebar: View {
    @Environment(AppModel.self) private var model
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let month = MiniMonth(navigation: model.calendarNavigation, today: model.now, calendar: model.calendar)
        VStack(alignment: .leading, spacing: 0) {
            Color.clear.frame(height: Theme.headerHeight)
            ModeSwitch()
            Button {} label: {
                Label("New event", systemImage: "plus")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Theme.onAccent)
                    .frame(maxWidth: .infinity, minHeight: 32)
                    .background(Theme.accent, in: RoundedRectangle(cornerRadius: 8))
            }
            .buttonStyle(.plain)
            .padding(.top, 12)

            miniMonth(month)
                .padding(.top, 18)
                .padding(.horizontal, 4)

            ForEach(groups, id: \.title) { group in
                VStack(alignment: .leading, spacing: 0) {
                    Text(group.title).font(Theme.labelBold).foregroundStyle(Theme.secondary)
                    Text(group.detail).font(Theme.label).foregroundStyle(Theme.secondary)
                }
                .padding(.horizontal, 8)
                .padding(.top, 16)
                .padding(.bottom, 4)
                ForEach(group.calendarIDs, id: \.self) { id in
                    calendarToggle(id)
                }
            }

            Spacer(minLength: 12)
            LinkButton(link: .addCalendarAccount) {
                SidebarRow(title: "Add calendar account", systemImage: "plus", iconColor: Theme.secondary, isSelected: false) {}
            }
        }
        .padding(.horizontal, 10)
        .padding(.bottom, 12)
    }

    private struct Group { let title: String; let detail: String; let calendarIDs: [EventCalendar.ID] }

    private var groups: [Group] {
        var groups = [Group(title: "On this Mac", detail: "No account needed",
                            calendarIDs: model.calendars.filter { $0.accountID == nil }.map(\.id))]
        for account in model.allAccounts {
            let ids = model.calendars.filter { $0.accountID == account.id }.map(\.id)
            if !ids.isEmpty { groups.append(Group(title: account.displayName, detail: account.serviceName, calendarIDs: ids)) }
        }
        return groups
    }

    private func calendarToggle(_ id: EventCalendar.ID) -> some View {
        @Bindable var model = model
        let index = model.calendars.firstIndex { $0.id == id }!
        return Toggle(isOn: $model.calendars[index].isVisible) {
            Text(model.calendars[index].name).font(Theme.body)
        }
        .toggleStyle(.checkbox)
        .tint(Color(account: model.calendars[index].colorHex, in: Appearance(colorScheme)))
        .padding(.horizontal, 8)
        .frame(height: 26)
    }

    private func miniMonth(_ month: MiniMonth) -> some View {
        VStack(spacing: 6) {
            HStack {
                Text(month.title).font(.system(size: 13, weight: .semibold))
                Spacer()
                Text(month.weekLabel).font(Theme.label).foregroundStyle(Theme.secondary)
            }
            .padding(.horizontal, 4)
            let columns = Array(repeating: GridItem(.flexible(), spacing: 0), count: 7)
            LazyVGrid(columns: columns, spacing: 2) {
                ForEach(Array(["M", "T", "W", "T", "F", "S", "S"].enumerated()), id: \.offset) { _, letter in
                    // IDs must differ from the day cells' in the same grid.
                    Text(letter).font(Theme.label).foregroundStyle(Theme.secondary).frame(height: 20)
                }
                ForEach(Array(month.cells.enumerated()), id: \.element.date) { _, cell in
                    Button {
                        model.calendarNavigation.anchor = cell.date
                    } label: {
                        Text("\(cell.day)")
                            .font(.system(size: 11, weight: cell.isToday ? .bold : .regular))
                            .foregroundStyle(cell.isToday ? Theme.onAccent : cell.isInMonth ? Theme.text : Theme.secondary)
                            .frame(width: 22, height: 22)
                            .background(cell.isToday ? Theme.accent : .clear, in: Circle())
                            .frame(maxWidth: .infinity, minHeight: 24)
                            .background(cell.isInShownWeek ? Theme.segmentTrack : .clear)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }
}
