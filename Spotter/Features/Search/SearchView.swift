import SwiftUI
import Matching
import SpotterModels
import SpotterSearch

/// The Search tab: owns its stack, the search field and the debounced store. Query and path live in the shared
/// `SearchNavigationState`, so a prefilled open and tab switches never lose what the user typed.
struct SearchView: View {
    @Bindable var navigation: SearchNavigationState
    var isSelected = true
    #if DEBUG
    /// Demo only: supplies the searched content and makes Search ready although the preview source store never
    /// ran `start()`. Absent in Release builds.
    var loadDemoContent: (@MainActor @Sendable () async -> [SourceContent])?
    #endif

    @State private var store = SearchStore()
    @Environment(ScheduleStore.self) private var scheduleStore
    @Environment(SourcesStore.self) private var sourcesStore
    @Environment(PreferencesStore.self) private var preferencesStore
    @Environment(PlaybackCoordinator.self) private var coordinator
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        // Until the source library has loaded there is no content and no enabled set; games stay searchable.
        let isLoaded = sourcesStore.hasLoaded || isDemoContent
        let enabled: Set<SourceID> =
            isLoaded ? Set(sourcesStore.sources.lazy.filter(\.isEnabled).map(\.id)) : []
        let trigger = SearchTrigger(
            query: navigation.query, requestID: navigation.requestID, gamesRevision: scheduleStore.gamesRevision,
            contentRevision: sourcesStore.contentRevision, enabledSourceIDs: enabled, isReady: isLoaded,
            isSelected: isSelected, isRoot: navigation.path.isEmpty, isForeground: scenePhase != .background)
        let visible = SearchResultsList.restricting(store.results, to: enabled)
        let isBlank = SearchEngine.normalizedQuery(navigation.query).isEmpty

        NavigationStack(path: $navigation.path) {
            Group {
                switch SearchPresentation.resolve(
                    isBlank: isBlank, results: visible, isSearching: store.isSearching, problem: store.problem)
                {
                case .prompt:
                    ContentUnavailableView("Search teams, games, channels", systemImage: "magnifyingglass")
                case .problem(let message):
                    ContentUnavailableView(
                        "Search Failed", systemImage: "exclamationmark.triangle", description: Text(message))
                case .searching:
                    ProgressView("Searching…").frame(maxWidth: .infinity, maxHeight: .infinity)
                case .noResults:
                    ContentUnavailableView {
                        Label("No Results", systemImage: "magnifyingglass")
                    } description: {
                        Text(emptyDescription(hasSources: isLoaded && sourcesStore.hasEnabledSources))
                    }
                case .results:
                    SearchResultsList(
                        results: visible, sourceNotice: sourceNotice(isLoaded: isLoaded), channelsProblem: store.problem,
                        saveProblem: preferencesStore.saveProblem
                    ) { result in
                        // The tapped row's own channel: the real coordinator validates source and channel.
                        let request = SearchPlaybackEntry.request(for: result)
                        Task { await coordinator.play(request) }
                    }
                }
            }
            .navigationTitle("Search")
            .searchable(text: $navigation.query, prompt: Text("Search teams, games, channels"))
            .toolbar {
                if store.isSearching && !isBlank {
                    ToolbarItem(placement: .topBarTrailing) { ProgressView().accessibilityLabel("Searching") }
                }
            }
            .navigationDestination(for: SearchRoute.self) { GameDetailView(gameID: $0.gameID) }
            // Inside the stack: pushing a game page releases Search's lease while the page takes its own.
            .liveScoreLease(
                needsPolling: isSelected && navigation.path.isEmpty
                    && (visible.games.contains(where: \.isLive)
                        || visible.teams.contains { $0.nextGame?.isLive == true }))
        }
        .task(id: trigger) {
            guard trigger.shouldSearch else {
                store.cancel()
                return
            }
            await store.update(
                query: trigger.query, games: scheduleStore.games, gamesRevision: trigger.gamesRevision,
                contentRevision: trigger.contentRevision, enabledSourceIDs: trigger.enabledSourceIDs,
                loadContent: contentLoader(ready: trigger.isReady))
        }
    }

    private var isDemoContent: Bool {
        #if DEBUG
        loadDemoContent != nil
        #else
        false
        #endif
    }

    private func contentLoader(ready: Bool) -> @MainActor @Sendable () async -> [SourceContent] {
        #if DEBUG
        if let loadDemoContent { return loadDemoContent }
        #endif
        return { [sourcesStore] in ready ? await sourcesStore.matchContent() : [] }
    }

    private func sourceNotice(isLoaded: Bool) -> LocalizedStringKey? {
        guard isLoaded else { return nil }
        if !sourcesStore.hasSources { return "Add an IPTV source to search channels" }
        if !sourcesStore.hasEnabledSources { return "All sources are off. Turn one on to search channels" }
        return nil
    }

    private func emptyDescription(hasSources: Bool) -> LocalizedStringKey {
        hasSources
            ? "Try different words, a team name or a channel name."
            : "Try different words or a team name. Add or enable an IPTV source to search channels."
    }
}

#if DEBUG
private struct SearchViewPreview: View {
    let query: String
    let scheduled = PreviewData.scheduleStore()

    var body: some View {
        SearchView(navigation: Self.navigation(query))
            .environment(scheduled)
            .environment(PreviewData.preferencesStore(PreviewData.preferences))
            .environment(PreviewData.demoSourcesStore())
            .environment(PreviewData.matchStore())
            .environment(PlaybackCoordinator.preview())
    }

    @MainActor static func navigation(_ query: String) -> SearchNavigationState {
        let state = SearchNavigationState()
        state.open(query)
        return state
    }
}

#Preview("Search – results, light") { SearchViewPreview(query: "a").preferredColorScheme(.light) }
#Preview("Search – results, dark") { SearchViewPreview(query: "a").preferredColorScheme(.dark) }
#Preview("Search – blank") { SearchViewPreview(query: "") }
#Preview("Search – no match, accessibility") {
    SearchViewPreview(query: "zzzzzz").dynamicTypeSize(.accessibility3)
}
#endif
