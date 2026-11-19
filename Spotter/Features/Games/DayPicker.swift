import SwiftUI
import SpotterFeed

struct DayPicker: View {
    @Binding var selection: ScheduleDay

    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    /// Roomier segments on iPhone; on iPad the toolbar shares the bar with the tab strip, so stay natural there.
    @ScaledMetric(relativeTo: .body) private var compactMinWidth: CGFloat = 224
    private var minWidth: CGFloat { horizontalSizeClass == .compact ? compactMinWidth : 0 }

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
