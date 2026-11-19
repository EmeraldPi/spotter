import SwiftUI
import SpotterFeed

struct GamesEmptyState: View {
    let day: ScheduleDay
    @Binding var filter: FeedFilter
    let isLoading: Bool

    var body: some View {
        if isLoading {
            ProgressView("Loading games…")
                .frame(maxWidth: .infinity, minHeight: 200)
        } else {
            ContentUnavailableView {
                Label(filter.liveOnly ? "No live games right now" : "No games \(day.rawValue)", systemImage: "sportscourt")
            } description: {
                if filter.liveOnly || filter.sport != nil {
                    Text("Try clearing your filters.")
                }
            } actions: {
                if filter.liveOnly || filter.sport != nil {
                    Button("Show all") { filter = FeedFilter() }
                        .buttonStyle(.glass)
                }
            }
        }
    }
}

#if DEBUG
#Preview("Empty – live filter") {
    GamesEmptyState(day: .today, filter: .constant(FeedFilter(liveOnly: true)), isLoading: false)
        .preferredColorScheme(.dark)
}
#endif
