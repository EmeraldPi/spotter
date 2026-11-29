import SwiftUI
import SpotterFeed

struct TVGamesView: View {
    @Environment(ScheduleStore.self) private var scheduleStore
    @Environment(PreferencesStore.self) private var preferencesStore
    @Environment(SourcesStore.self) private var sourcesStore

    @State private var day: ScheduleDay
    @State private var filter = FeedFilter()
    @State private var path: [GameRoute]

    init(initialDay: ScheduleDay? = nil) {
        _day = State(initialValue: initialDay ?? InitialDayArgument.value ?? .today)
        _path = State(initialValue: InitialGameArgument.value.map { [.game(id: $0)] } ?? [])
    }

    var body: some View {
        let feed = HomeFeedBuilder.build(
            games: scheduleStore.games, day: day, filter: filter,
            preferences: preferencesStore.preferences, now: scheduleStore.feedNow(.now), calendar: .current)
        let hasLive = feed.featured.contains(where: \.isLive) || feed.rows.contains { $0.games.contains(where: \.isLive) }

        let presentation = GamesEmptyPresentation.resolve(
            hasFetched: scheduleStore.lastFullFetch != nil, isRefreshing: scheduleStore.isRefreshing,
            problem: scheduleStore.refreshProblem, filter: filter)

        NavigationStack(path: $path) {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 48) {
                    HStack {
                        Text("Spotter")
                            .font(.largeTitle.bold())
                        Spacer()
                        TVChoiceButtons(title: "Day", options: ScheduleDay.allCases, label: \.title, selection: $day)
                    }
                    .padding(.horizontal, 80)
                    // A full-width section, so Up from the chips reaches the Day buttons at the far right.
                    .focusSection()
                    FilterChipRow(filter: $filter, availableSports: feed.availableSports)
                        .padding(.horizontal, 64)
                        .scrollClipDisabled()
                        .focusSection()
                    if let problem = scheduleStore.refreshProblem, !(feed.isEmpty && presentation.hidesInlineProblemFootnote) {
                        Text(problem)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 80)
                    }
                    if !sourcesStore.hasSources {
                        TVSourcesBanner()
                            .padding(.horizontal, 80)
                    }
                    if feed.isEmpty {
                        GamesEmptyState(
                            presentation: presentation, day: day, filter: $filter,
                            retry: { await scheduleStore.refresh() })
                            .padding(.horizontal, 80)
                    } else {
                        if !feed.featured.isEmpty {
                            TVFeaturedRow(games: feed.featured, preferences: preferencesStore.preferences)
                        }
                        ForEach(feed.rows) { row in
                            TVLeagueRow(row: row)
                        }
                    }
                }
                .padding(.vertical, 40)
            }
            .navigationDestination(for: GameRoute.self) { route in
                switch route {
                case .game(let id):
                    TVGameDetailView(gameID: id)
                case .league(let id):
                    TVLeagueGamesView(leagueID: id, day: day, filter: filter)
                }
            }
        }
        .liveScoreLease(needsPolling: hasLive)
    }
}
