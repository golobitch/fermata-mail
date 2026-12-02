import FermataScreens
import Foundation
import SwiftUI

/// The Snooze menu's times (task 2.4): three hours on, then 08:00 tomorrow, on Saturday, and
/// on Monday, in the model's calendar.
enum SnoozeTimes {
    struct Option: Equatable {
        let title: String
        let date: Date
    }

    static func options(now: Date, calendar: Calendar) -> [Option] {
        let today = calendar.startOfDay(for: now)
        func eight(daysOn days: Int) -> Date {
            let day = calendar.date(byAdding: .day, value: days, to: today) ?? today
            return calendar.date(bySettingHour: 8, minute: 0, second: 0, of: day) ?? day
        }
        /// The next given weekday after today (Gregorian: 1 Sunday … 7 Saturday).
        func next(_ weekday: Int) -> Date {
            let current = calendar.component(.weekday, from: today)
            let ahead = (weekday - current + 7) % 7
            return eight(daysOn: ahead == 0 ? 7 : ahead)
        }
        return [
            Option(title: "Later Today", date: now.addingTimeInterval(3 * 3_600)),
            Option(title: "Tomorrow", date: eight(daysOn: 1)),
            Option(title: "This Weekend", date: next(7)),
            Option(title: "Next Week", date: next(2)),
        ]
    }
}


/// The toolbar's Snooze button (task 2.4): the four times, or a chosen one.
struct SnoozeMenu: View {
    @Environment(AppModel.self) private var model
    @State private var choosing = false
    @State private var chosen = Date()

    var body: some View {
        Menu {
            ForEach(SnoozeTimes.options(now: Date(), calendar: model.calendar), id: \.title) { option in
                Button(option.title) { MailActions(model: model).snoozeSelection(until: option.date) }
            }
            Divider()
            Button("Choose…") {
                chosen = Date().addingTimeInterval(3_600)
                choosing = true
            }
        } label: {
            Image(systemName: "clock").font(.system(size: 15)).foregroundStyle(Theme.toolbarIcon)
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .help("Snooze")
        .accessibilityLabel("Snooze")
        .popover(isPresented: $choosing) {
            VStack(alignment: .trailing, spacing: 10) {
                DatePicker("Snooze until", selection: $chosen, in: Date()...)
                    .datePickerStyle(.graphical)
                Button("Snooze") {
                    MailActions(model: model).snoozeSelection(until: chosen)
                    choosing = false
                }
                .keyboardShortcut(.defaultAction)
            }
            .padding(14)
        }
    }
}
