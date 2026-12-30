import SwiftUI
import SpotterFeed

struct TVLeagueGamesView: View {
    let leagueID: String
    let day: ScheduleDay
    let filter: FeedFilter

    @Environment(ScheduleStore.self) private var scheduleStore
    @Environment(PreferencesStore.self) private var preferencesStore

    private let columns = Array(repeating: GridItem(.flexible(), spacing: 40), count: 3)

    var body: some View {
        let feed = HomeFeedBuilder.build(
            games: scheduleStore.games, day: day, filter: filter,
            preferences: preferencesStore.preferences, now: scheduleStore.feedNow(.now), calendar: .current)
        let row = feed.rows.first { $0.id == leagueID }
        let hasLive = row?.games.contains(where: \.isLive) ?? false

        Group {
            if let row {
                ScrollView {
                    VStack(spacing: 40) {
                        TVScrollingTitle(title: row.league.name)
                        LazyVGrid(columns: columns, spacing: 40) {
                            ForEach(row.games) { game in
                                TVCompactGameCard(game: game)
                            }
                        }
                    }
                    .padding(.horizontal, 80)
                    .padding(.vertical, 40)
                }
                .toolbar(.hidden, for: .navigationBar)
            } else {
                ContentUnavailableView("No games", systemImage: "sportscourt",
                    description: Text("There are no games in this league for the selected day."))
                    .navigationTitle("League")
            }
        }
        .liveScoreLease(needsPolling: hasLive)
    }
}
