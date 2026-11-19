import SwiftUI
import SpotterFeed

struct DayPicker: View {
    @Binding var selection: ScheduleDay

    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    /// Roomier segments so both labels get even padding; narrower on iPad, where the bar is shared with the tab strip.
    @ScaledMetric(relativeTo: .body) private var compactMinWidth: CGFloat = 224
    @ScaledMetric(relativeTo: .body) private var regularMinWidth: CGFloat = 180
    private var minWidth: CGFloat { horizontalSizeClass == .compact ? compactMinWidth : regularMinWidth }

    var body: some View {
        Picker("Day", selection: $selection) {
            ForEach(ScheduleDay.allCases, id: \.self) { day in
                Text(day.title).tag(day)
            }
        }
        .pickerStyle(.segmented)
        .frame(minWidth: minWidth)
        .fixedSize()
    }
}
