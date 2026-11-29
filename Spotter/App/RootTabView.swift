import Foundation
import SwiftUI
import UIKit
import Playback

struct RootTabView: View {
    @State private var selection: AppTab = InitialTabArgument.value ?? .games
    @State private var searchNavigation = RootTabView.makeSearchNavigation()
    @State private var viewport = CGSize.zero
    @Environment(\.scenePhase) private var scenePhase
    @Environment(PlaybackCoordinator.self) private var coordinator

    var body: some View {
        TabView(selection: $selection) {
            Tab("Games", systemImage: "sportscourt", value: AppTab.games) {
                GamesView()
            }
            Tab("Multiview", systemImage: "rectangle.split.2x2", value: AppTab.multiview) {
                MultiviewView()
            }
            Tab("Sources", systemImage: "antenna.radiowaves.left.and.right", value: AppTab.sources) {
                SourcesView()
            }
            Tab("Settings", systemImage: "gearshape", value: AppTab.settings) {
                settingsView
            }
            Tab(value: AppTab.search, role: .search) {
                searchView
            }
        }
        // Selecting the search tab focuses the field and raises the keyboard,
        // instead of waiting for a second tap on the field.
        .tabViewSearchActivation(.searchTabSelection)
        .tabBarMinimizeBehavior(.onScrollDown)
        // Playback context hooks run for every tab and call the coordinator synchronously (never in a Task).
        .onGeometryChange(for: CGSize.self) { $0.size } action: { size in
            viewport = size
            applyPlaybackContext()
        }
        .onChange(of: selection) { applyPlaybackContext() }
        .onChange(of: scenePhase) { applyPlaybackContext() }
        .onChange(of: coordinator.multiviewNavigationID) { _, id in
            guard let id else { return }
            selection = .multiview
            coordinator.acknowledgeMultiviewNavigation(id: id)
            applyPlaybackContext()
        }
        .fullScreenCover(item: PlayerPresentation.binding(coordinator: coordinator)) { controller in
            // `.id` keeps a replacing player (B) from reusing A's view state.
            PlayerView(controller: controller).id(controller.id)
        }
        .sheet(item: MultiviewPresentation.admission(coordinator: coordinator, presenter: .root)) { addition in
            MultiviewReplacementChooser(addition: addition).id(addition.id)
        }
        .alert("Stream unavailable", isPresented: SourceRefusalPresentation.isPresented(coordinator: coordinator)) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(coordinator.sourceRefusalMessage ?? "")
        }
        .environment(\.openTab, OpenTabAction { selection = $0 })
        .environment(\.openSearch, OpenSearchAction { query in
            searchNavigation.open(query)
            selection = .search
        })
        #if DEBUG
        .task { await runPlaybackDemo() }
        .overlay {
            // `-SpotterProgressDemo` shows the load-progress states over the app.
            if ProcessInfo.processInfo.arguments.contains("-SpotterProgressDemo") {
                LoadProgressGallery()
            }
        }
        #endif
    }

    @ViewBuilder private var searchView: some View {
        #if DEBUG
        if DemoContentArgument.isEnabled {
            // Demo: searches the injected demo library, never the (never-started) source cache.
            SearchView(
                navigation: searchNavigation, isSelected: selection == .search,
                loadDemoContent: { await Phase5PreviewData.content(for: InitialPhase5Argument.value ?? .search) })
        } else {
            SearchView(navigation: searchNavigation, isSelected: selection == .search)
        }
        #else
        SearchView(navigation: searchNavigation, isSelected: selection == .search)
        #endif
    }

    @ViewBuilder private var settingsView: some View {
        #if DEBUG
        SettingsView(initialPath: Phase5PreviewData.settingsPath(for: InitialPhase5Argument.value))
        #else
        SettingsView()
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
    /// `-SpotterPlaybackDemo`: presents fake media through the real coordinator and UI.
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
            selectedTab: selection, scenePhase: scenePhase,
            visibleLimit: MultiviewViewport.visibleLimit(
                isPhone: UIDevice.current.isPhone, size: viewport))
    }
}

extension UIDevice {
    /// The one typed idiom read in shared code (the `tv-no-idiom` rule allows `userInterfaceIdiom` only in this file).
    var isPhone: Bool { userInterfaceIdiom == .phone }
}
