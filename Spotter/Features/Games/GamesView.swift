import SwiftUI
import SpotterFeed

struct GamesView: View {
    @Environment(ScheduleStore.self) private var scheduleStore
    @Environment(PreferencesStore.self) private var preferencesStore
    @Environment(SourcesStore.self) private var sourcesStore

    @State private var day: ScheduleDay
    @State private var filter = FeedFilter()
    @State private var path: [GameRoute]

    init(initialDay: ScheduleDay? = nil, initialPath: [GameRoute]? = nil) {
        _day = State(initialValue: initialDay ?? InitialDayArgument.value ?? .today)
        _path = State(initialValue: initialPath ?? InitialGameArgument.value.map { [.game(id: $0)] } ?? [])
    }

    var body: some View {
        NavigationStack(path: $path) {
            // The timeline and the polling lease belong to the stack's ROOT content, not the stack: a pushed page
            // covers the root (its onDisappear releases the lease), so each visible screen owns its own demand.
            // Re-evaluated every minute while on screen, so a kickoff crossing moves the feed and starts polling
            // without any user action. The timeline pauses off-screen and in the background.
            TimelineView(.everyMinute) { context in
                content(now: scheduleStore.feedNow(context.date))
            }
        }
    }

    @ViewBuilder
    private func content(now: Date) -> some View {
        let feed = HomeFeedBuilder.build(
            games: scheduleStore.games, day: day, filter: filter,
            preferences: preferencesStore.preferences, now: now, calendar: .current,
            staleLiveGameIDs: scheduleStore.staleLiveGameIDs)
        // Lease demand ignores stale presentation: under Live-only a stale game leaves the presentation
        // feed, and deriving demand from it would cancel the very polls that can recover it.
        let demandFeed = scheduleStore.staleLiveGameIDs.isEmpty ? feed : HomeFeedBuilder.build(
            games: scheduleStore.games, day: day, filter: filter,
            preferences: preferencesStore.preferences, now: now, calendar: .current,
            staleLiveGameIDs: [])
        let visibleGames = demandFeed.featured + demandFeed.rows.flatMap(\.games)
        let needsPolling = ScheduleStore.needsPolling(in: visibleGames, now: now)

        let presentation = GamesEmptyPresentation.resolve(
            hasFetched: scheduleStore.lastFullFetch != nil, isRefreshing: scheduleStore.isRefreshing,
            problem: scheduleStore.refreshProblem, filter: filter)

        ScrollView {
            LazyVStack(alignment: .leading, spacing: 20) {
                FilterChipRow(filter: $filter, availableSports: feed.availableSports)
                if let problem = scheduleStore.refreshProblem, !(feed.isEmpty && presentation.hidesInlineProblemFootnote) {
                    Text(problem)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .padding(.horizontal)
                }
                if !sourcesStore.hasSources {
                    SourcesBanner()
                        .padding(.horizontal)
                }
                if feed.isEmpty {
                    GamesEmptyState(
                        presentation: presentation, day: day, filter: $filter,
                        retry: { await scheduleStore.refresh() })
                        .padding(.horizontal)
                } else {
                    if !feed.featured.isEmpty {
                        FeaturedRow(games: feed.featured, preferences: preferencesStore.preferences)
                    }
                    ForEach(feed.rows) { row in
                        LeagueRowView(row: row)
                    }
                }
            }
            .padding(.vertical)
        }
        .navigationTitle("Spotter")
        .toolbarTitleDisplayMode(.inlineLarge)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                DayPicker(selection: $day)
            }
            .sharedBackgroundVisibility(.hidden)
        }
        .refreshable { await scheduleStore.refresh() }
        .navigationDestination(for: GameRoute.self) { route in
            switch route {
            case .game(let id):
                GameDetailView(gameID: id)
            case .league(let id):
                LeagueGamesView(leagueID: id, day: day, filter: filter)
            }
        }
        .environment(\.staleLiveGameIDs, feed.staleLiveGameIDs)
        .environment(\.feedNowForLiveCards, now)
        .liveScoreLease(needsPolling: needsPolling)
    }
}

#if DEBUG
#Preview("Games – today") {
    GamesView()
        .environment(PreviewData.scheduleStore())
        .environment(PreviewData.preferencesStore(PreviewData.preferences))
        .environment(PreviewData.sourcesStore())
        .environment(PreviewData.matchStore())
        .preferredColorScheme(.dark)
}

#Preview("Games – tomorrow") {
    GamesView(initialDay: .tomorrow)
        .environment(PreviewData.scheduleStore())
        .environment(PreviewData.preferencesStore(PreviewData.preferences))
        .environment(PreviewData.sourcesStore())
        .environment(PreviewData.matchStore())
        .preferredColorScheme(.dark)
}

#Preview("Games – empty") {
    GamesView()
        .environment(ScheduleStore(previewGames: []))
        .environment(PreviewData.preferencesStore())
        .environment(PreviewData.sourcesStore())
        .environment(PreviewData.matchStore())
        .preferredColorScheme(.dark)
}

// Ghost guard: the same frozen-penalties game 5 minutes before its 4 h soccer cutoff, then 4 h old. Both are built
// relative to `.now`, so the boundary is reproducible whenever the preview renders.
#Preview("Ghost guard – before cutoff") {
    GamesView()
        .environment(GhostGuardPreviewData.scheduleStore(games: Array(GhostGuardPreviewData.previewGames(now: .now).prefix(1))))
        .environment(PreviewData.preferencesStore())
        .environment(PreviewData.sourcesStore())
        .environment(PreviewData.matchStore())
}

#Preview("Ghost guard – at cutoff") {
    GamesView()
        .environment(GhostGuardPreviewData.scheduleStore(
            games: Array(GhostGuardPreviewData.previewGames(now: .now, soccerAge: 4 * 3600).prefix(1))))
        .environment(PreviewData.preferencesStore())
        .environment(PreviewData.sourcesStore())
        .environment(PreviewData.matchStore())
}

#Preview("Ghost guard – long MMA card") {
    GamesView()
        .environment(GhostGuardPreviewData.scheduleStore(games: Array(GhostGuardPreviewData.previewGames(now: .now).suffix(1))))
        .environment(PreviewData.preferencesStore())
        .environment(PreviewData.sourcesStore())
        .environment(PreviewData.matchStore())
}
#endif
