import SwiftUI
import SpotterFeed

struct GamesView: View {
    @Environment(ScheduleStore.self) private var scheduleStore
    @Environment(PreferencesStore.self) private var preferencesStore
    @Environment(SourcesStore.self) private var sourcesStore

    @State private var day: ScheduleDay
    @State private var filter = FeedFilter()
    @State private var path: [GameRoute]
    @State private var heroTargetOwner = UUID()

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
        let needsPolling = ScheduleStore.needsPolling(in: feed.pollingGames, now: now)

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
        .heroTargets(feed.heroTargetIDs, owner: heroTargetOwner)
    }
}

#if DEBUG
/// Hosted-screen-proof test seam (#13, correction): DEBUG-only construction starting the real screen
/// under a filter (Live-only) without synthesizing chip taps. Absent from Release entirely.
extension GamesView {
    init(initialDay: ScheduleDay? = nil, initialPath: [GameRoute]? = nil, initialFilter: FeedFilter) {
        self.init(initialDay: initialDay, initialPath: initialPath)
        _filter = State(initialValue: initialFilter)
    }
}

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

/// Publishes this Games screen's hero refresh targets (#11) to the store's owner-counted cache:
/// on appear and whenever the rendered feed's targets change (minute timeline rebuilds at
/// kickoff included), and removed on disappear. Selection only — no fetches start here.
private struct HeroTargetsModifier: ViewModifier {
    let targetIDs: Set<String>
    let owner: UUID
    @Environment(ScheduleStore.self) private var scheduleStore

    func body(content: Content) -> some View {
        content
            .onAppear { scheduleStore.setHeroTargets(targetIDs, owner: owner) }
            .onChange(of: targetIDs) { _, newValue in
                scheduleStore.setHeroTargets(newValue, owner: owner)
            }
            .onDisappear { scheduleStore.removeHeroTargets(owner: owner) }
    }
}

extension View {
    fileprivate func heroTargets(_ targetIDs: Set<String>, owner: UUID) -> some View {
        modifier(HeroTargetsModifier(targetIDs: targetIDs, owner: owner))
    }
}
