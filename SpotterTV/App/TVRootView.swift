import SwiftUI

struct TVRootView: View {
    @State private var selection: AppTab = InitialTabArgument.value ?? .games
    @State private var searchNavigation = TVRootView.makeSearchNavigation()
    @State private var tabBarFade = TVTabBarFadeController()
    @State private var settingsReturn = TVSettingsReturnPolicy()
    @Environment(\.scenePhase) private var scenePhase
    @Environment(PlaybackCoordinator.self) private var coordinator

    var body: some View {
        TabView(selection: $selection) {
            Tab("Games", systemImage: "sportscourt", value: AppTab.games) {
                TVGamesView()
            }
            Tab("Multiview", systemImage: "rectangle.split.2x2", value: AppTab.multiview) {
                TVMultiviewView()
            }
            Tab("Sources", systemImage: "antenna.radiowaves.left.and.right", value: AppTab.sources) {
                TVSourcesView()
            }
            Tab("Settings", systemImage: "gearshape", value: AppTab.settings) {
                settingsView
            }
            Tab(value: AppTab.search, role: .search) {
                searchView
            }
        }
        // The system top bar hides while the selected tab scrolls and returns at the scroll
        // top (see TVTabBarFadeController); focus alone never hides it. No layout effect.
        .onAppear { tabBarFade.start() }
        .onDisappear { tabBarFade.stop() }
        // Playback context hooks run for every tab and call the coordinator synchronously (never in a Task).
        // TV has no viewport input: the limit is the constant four-tile large-screen path.
        .onChange(of: selection, initial: true) { applyPlaybackContext(); tabBarFade.selectionChanged() }
        .onChange(of: scenePhase) { applyPlaybackContext() }
        // Tracked here, not in Settings: the root updates whichever tab is open.
        .onChange(of: selection == .settings && scenePhase != .background) { _, isOpen in
            settingsReturn.settingsOpenChanged(isOpen)
        }
        .onChange(of: coordinator.multiviewNavigationID) { _, id in
            guard let id else { return }
            selection = .multiview
            coordinator.acknowledgeMultiviewNavigation(id: id)
            applyPlaybackContext()
        }
        .alert("Stream unavailable", isPresented: SourceRefusalPresentation.isPresented(coordinator: coordinator)) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(coordinator.sourceRefusalMessage ?? "")
        }
        // Specified presentation (review 5): the shared ID-scoped binding. Menu dismisses the cover and ends in `closeSingle(id:)`.
        .fullScreenCover(item: PlayerPresentation.binding(coordinator: coordinator)) { controller in
            TVPlayerView(controller: controller).id(controller.id)
        }
        // The Multiview-full chooser, from the root when no player is up (the player presents it itself otherwise).
        .sheet(item: MultiviewPresentation.admission(coordinator: coordinator, presenter: .root)) { addition in
            TVReplacementChooser(addition: addition).id(addition.id)
        }
        #if DEBUG
        .task { await runPlaybackDemo() }
        #endif
        .environment(\.openTab, OpenTabAction { selection = $0 })
        .environment(\.openSearch, OpenSearchAction { query in
            searchNavigation.open(query)
            selection = .search
        })
    }

    @ViewBuilder private var settingsView: some View {
        #if DEBUG
        TVSettingsView(
            initialPath: Phase5PreviewData.settingsPath(for: InitialPhase5Argument.value),
            tabBarFade: tabBarFade, resetCount: settingsReturn.resetCount)
        #else
        TVSettingsView(tabBarFade: tabBarFade, resetCount: settingsReturn.resetCount)
        #endif
    }

    @ViewBuilder private var searchView: some View {
        #if DEBUG
        if DemoContentArgument.isEnabled {
            // Demo: searches the injected demo library, never the (never-started) source cache.
            TVSearchView(
                navigation: searchNavigation, isSelected: selection == .search,
                loadDemoContent: { await Phase5PreviewData.content(for: InitialPhase5Argument.value ?? .search) })
        } else {
            TVSearchView(navigation: searchNavigation, isSelected: selection == .search)
        }
        #else
        TVSearchView(navigation: searchNavigation, isSelected: selection == .search)
        #endif
    }

    /// The shared Search state; a Phase 5 demo opens its query once, here, not on every appear.
    private static func makeSearchNavigation() -> SearchNavigationState {
        let state = SearchNavigationState()
        #if DEBUG
        if let scenario = InitialPhase5Argument.value {
            let query = Phase5PreviewData.query(for: scenario)
            if !query.isEmpty { state.open(query) }
        }
        #endif
        return state
    }

    #if DEBUG
    /// `-SpotterPlaybackDemo` / `-SpotterMultiviewDemo`: presents fake media through the real coordinator and UI. A Multiview
    /// scenario seeds its tiles and opens its chooser/picker, and the playback scenarios are single-player.
    private func runPlaybackDemo() async {
        if let multiviewScenario = InitialMultiviewArgument.value {
            applyPlaybackContext()
            coordinator.seedMultiviewDemo(multiviewScenario)
            await coordinator.presentMultiviewDemoInteraction(multiviewScenario)
            return
        }
        guard let scenario = InitialPlaybackArgument.value else { return }
        applyPlaybackContext()
        await coordinator.play(PlaybackPreviewData.request(scenario))
        guard scenario == .replacement else { return }
        do { try await Task.sleep(for: .seconds(2)) } catch { return }
        await coordinator.play(PlaybackPreviewData.replacementRequest)
    }
    #endif

    private func applyPlaybackContext() {
        coordinator.applyContext(
            selectedTab: selection, scenePhase: scenePhase, visibleLimit: MultiviewViewport.televisionLimit)
    }
}
