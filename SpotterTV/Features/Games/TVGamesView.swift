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
        let needsPolling = Self.needsPolling(feed: demandFeed, now: now)

        let presentation = GamesEmptyPresentation.resolve(
            hasFetched: scheduleStore.lastFullFetch != nil, isRefreshing: scheduleStore.isRefreshing,
            problem: scheduleStore.refreshProblem, filter: filter)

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
        .environment(\.staleLiveGameIDs, feed.staleLiveGameIDs)
        .environment(\.feedNowForLiveCards, now)
        .liveScoreLease(needsPolling: needsPolling)
    }
}

extension TVGamesView {
    /// The Games feed's polling demand at `now`: the same visible Featured + row games the iOS Games screen feeds
    /// to `ScheduleStore.needsPolling` (live, or starting within 15 minutes; never final or past the sport cutoff).
    /// Pure, with an explicit `now`, so hosted tests drive the minute timeline's decisions without rendering
    /// `TimelineView` or sleeping.
    static func needsPolling(feed: HomeFeed, now: Date) -> Bool {
        ScheduleStore.needsPolling(in: feed.featured + feed.rows.flatMap(\.games), now: now)
    }
}
