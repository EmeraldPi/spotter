import SwiftUI
import Matching
import SpotterModels
import SpotterSearch

/// The Search tab on tvOS: it owns its stack, the search field and the debounced store. Query and path live in the shared
/// `SearchNavigationState`, so a prefilled open and tab switches never lose what the user typed. The phone `SearchView`'s
/// glue, with TV rows and the TV game page.
struct TVSearchView: View {
    @Bindable var navigation: SearchNavigationState
    var isSelected = true
    #if DEBUG
    /// Demo only: supplies the searched content and makes Search ready although the preview source store never
    /// ran `start()`. Absent in Release builds.
    var loadDemoContent: (@MainActor @Sendable () async -> [SourceContent])?
    #endif

    @State private var store = SearchStore()
    /// The channel row whose player is up: when that player closes, focus goes back to the row (the system would otherwise
    /// restore it to the search keyboard after a typed query).
    @FocusState private var focusedChannel: ChannelSearchResult.ID?
    @State private var openerID: ChannelSearchResult.ID?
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
        let visible = TVSearchResultsList.restricting(store.results, to: enabled)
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
                    TVSearchResultsList(
                        results: visible, sourceNotice: sourceNotice(isLoaded: isLoaded), channelsProblem: store.problem,
                        saveProblem: preferencesStore.saveProblem, isSearching: store.isSearching && !isBlank,
                        focus: $focusedChannel
                    ) { result in
                        // The selected row's own channel: the real coordinator validates source and channel.
                        openerID = result.id
                        let request = SearchPlaybackEntry.request(for: result)
                        Task { await coordinator.play(request) }
                    }
                }
            }
            // No visible title (owner): redundant with the Search tab, and the system commits the
            // nav-bar title with the tab swap while the `.searchable` field/keyboard presentation
            // follows — the split read as a ~1 s pop-in. The heading survives only as a non-visual
            // VoiceOver header, the TVSettingsScreen pattern.
            .overlay(alignment: .topLeading) {
                Text("Search")
                    .accessibilityAddTraits(.isHeader)
                    .frame(width: 1, height: 1)
                    .opacity(0)
                    .allowsHitTesting(false)
                    .accessibilityHidden(false)
            }
            .searchable(text: $navigation.query, prompt: Text("Search teams, games, channels"))
            .navigationDestination(for: SearchRoute.self) { TVGameDetailView(gameID: $0.gameID) }
            // Inside the stack: pushing a game page releases Search's lease while the page takes its own.
            .liveScoreLease(
                needsPolling: isSelected && navigation.path.isEmpty
                    && (visible.games.contains(where: \.isLive)
                        || visible.teams.contains { $0.nextGame?.isLive == true }))
        }
        .onChange(of: coordinator.singlePlayer != nil) { _, hasPlayer in
            guard !hasPlayer, isSelected, let id = openerID else { return }
            openerID = nil
            Task {
                try? await Task.sleep(for: .milliseconds(400))
                focusedChannel = id
            }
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
