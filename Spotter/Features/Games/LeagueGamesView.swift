import SwiftUI
import SpotterFeed

struct LeagueGamesView: View {
    let leagueID: String
    let day: ScheduleDay
    let filter: FeedFilter

    @Environment(ScheduleStore.self) private var scheduleStore
    @Environment(PreferencesStore.self) private var preferencesStore

    var body: some View {
        TimelineView(.everyMinute) { context in
            content(now: scheduleStore.feedNow(context.date))
        }
    }

    @ViewBuilder
    private func content(now: Date) -> some View {
        let feed = HomeFeedBuilder.build(
            games: scheduleStore.games, day: day, filter: filter,
            preferences: preferencesStore.preferences, now: now, calendar: .current)
        let row = feed.rows.first { $0.id == leagueID }
        let needsPolling = ScheduleStore.needsPolling(in: row?.games ?? [], now: now)

        Group {
            if let row {
                List(row.games) { game in
                    CompactGameCard(game: game, surface: .wide)
                        .listRowBackground(Color.clear)
                        .listRowSeparator(.hidden)
                }
                .listStyle(.plain)
                .navigationTitle(row.league.name)
            } else {
                ContentUnavailableView("No games", systemImage: "sportscourt",
                    description: Text("There are no games in this league for the selected day."))
                    .navigationTitle("League")
            }
        }
        .navigationBarTitleDisplayMode(.inline)
        .liveScoreLease(needsPolling: needsPolling)
    }
}
