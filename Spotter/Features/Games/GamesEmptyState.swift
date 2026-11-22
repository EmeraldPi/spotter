import SwiftUI
import SpotterFeed

struct GamesEmptyState: View {
    let presentation: GamesEmptyPresentation
    let day: ScheduleDay
    @Binding var filter: FeedFilter
    let retry: () async -> Void

    var body: some View {
        switch presentation {
        case .loading:
            ProgressView("Loading games…")
                .frame(maxWidth: .infinity, minHeight: 200)
        case .unavailable(let message):
            ContentUnavailableView {
                Label("Couldn't load games", systemImage: "wifi.exclamationmark")
            } description: {
                Text(message)
            } actions: {
                Button("Retry") { Task { await retry() } }
                    .buttonStyle(.glass)
            }
        case .filtered:
            ContentUnavailableView {
                Label(filter.liveOnly ? "No live games right now" : "No games \(day.rawValue)", systemImage: "sportscourt")
            } description: {
                Text("Try clearing your filters.")
            } actions: {
                Button("Show all") { filter = FeedFilter() }
                    .buttonStyle(.glass)
            }
        case .empty:
            ContentUnavailableView {
                Label("No games \(day.rawValue)", systemImage: "sportscourt")
            }
        }
    }
}

#if DEBUG
#Preview("Empty – live filter") {
    GamesEmptyState(presentation: .filtered, day: .today, filter: .constant(FeedFilter(liveOnly: true)), retry: {})
        .preferredColorScheme(.dark)
}

#Preview("Empty – couldn't load") {
    GamesEmptyState(presentation: .unavailable("Couldn't reach ESPN."), day: .today, filter: .constant(FeedFilter()), retry: {})
        .preferredColorScheme(.dark)
}
#endif
