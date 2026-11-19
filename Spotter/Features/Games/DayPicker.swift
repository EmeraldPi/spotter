import SwiftUI
import SpotterFeed

struct DayPicker: View {
    @Binding var selection: ScheduleDay

    var body: some View {
        Picker("Day", selection: $selection) {
            ForEach(ScheduleDay.allCases, id: \.self) { day in
                Text(day.title).tag(day)
            }
        }
        .pickerStyle(.segmented)
        .fixedSize()
    }
}
