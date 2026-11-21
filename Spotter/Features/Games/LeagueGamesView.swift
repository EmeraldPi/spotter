import SwiftUI
import SpotterFeed

struct LeagueGamesView: View {
    let leagueID: String
    let day: ScheduleDay
    let filter: FeedFilter

    @Environment(ScheduleStore.self) private var scheduleStore
    @State private var leaseOwner = UUID()
    @Environment(PreferencesStore.self) private var preferencesStore

    var body: some View {
        let feed = HomeFeedBuilder.build(
            games: scheduleStore.games, day: day, filter: filter,
            preferences: preferencesStore.preferences, now: .now, calendar: .current)
        let row = feed.rows.first { $0.id == leagueID }
        let hasLive = row?.games.contains(where: \.isLive) ?? false

        Group {
            if let row {
                List(row.games) { game in
                    CompactGameCard(game: game)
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
        // Each screen holds its own lease, so another screen appearing or disappearing cannot cancel it.
        .onAppear { scheduleStore.setLiveContentVisible(hasLive, owner: leaseOwner) }
        .onChange(of: hasLive) { _, live in scheduleStore.setLiveContentVisible(live, owner: leaseOwner) }
        .onDisappear { scheduleStore.setLiveContentVisible(false, owner: leaseOwner) }
    }
}
