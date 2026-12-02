import FermataScreens
import SwiftUI

/// Day view: the time grid with one column.
struct DayView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        TimeGrid(columns: WeekLayout.columns(for: model.calendarNavigation.range(model.calendar), model: model))
    }
}
