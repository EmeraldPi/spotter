import SwiftUI
import Storage

@main
struct SpotterTVApp: App {
    @State private var scheduleStore: ScheduleStore
    @State private var preferencesStore: PreferencesStore
    @State private var matchStore: MatchStore
    @State private var sourcesStore: SourcesStore
    @State private var channelLogoCache = ChannelLogoCache()
    @State private var playbackCoordinator: PlaybackCoordinator
    private let isDemo: Bool
    @Environment(\.scenePhase) private var scenePhase

    init() {
        #if DEBUG
        if DemoContentArgument.isEnabled {
            // Demo mode makes no ESPN schedule or IPTV requests (team logos still load).
            isDemo = true
            // `-SpotterNoLogos` keeps the same games without either ESPN logo URL (no logo request from a UI test).
            // Same pinned factory either way: logo removal applies to the games only, never the demo clock.
            _scheduleStore = State(initialValue: PreviewData.scheduleStore(
                transform: TVNoLogosArgument.isEnabled ? TVNoLogosArgument.withoutLogos : { $0 }))
            _preferencesStore = State(initialValue: PreviewData.preferencesStore(
                InitialPhase5Argument.value.map(Phase5PreviewData.preferences(for:)) ?? PreviewData.preferences))
            _matchStore = State(initialValue: PreviewData.matchStore())
            _sourcesStore = State(initialValue: TVEmptyLibraryArgument.isEnabled
                ? PreviewData.sourcesStore() : PreviewData.demoSourcesStore())
            // Demo: fake engines and a no-op runtime; no production engine or audio session is ever created.
            let coordinator = PlaybackCoordinator.preview(scenario: InitialPlaybackArgument.value)
            let playbackDemoActive = InitialPlaybackArgument.value != nil || InitialMultiviewArgument.value != nil
            coordinator.restrictSources(to: Phase5PreviewData.availableSourceIDs(playbackDemoActive: playbackDemoActive))
            _playbackCoordinator = State(initialValue: coordinator)
            return
        }
        #endif
        isDemo = false
        _playbackCoordinator = State(initialValue: DemoContentArgument.isUnitTestHost
            ? previewCoordinator() : PlaybackCoordinator(runtime: PlaybackRuntime.live()))
        // One preferences store serves the views and the source store's live refresh-interval reads.
        let preferences = PreferencesStore()
        #if DEBUG
        // `-SpotterOfflineSchedule`: production everything except an offline, game-less schedule (never contacts ESPN).
        _scheduleStore = State(initialValue: TVOfflineScheduleArgument.isEnabled
            ? ScheduleStore(previewGames: []) : ScheduleStore())
        #else
        _scheduleStore = State(initialValue: ScheduleStore())
        #endif
        _preferencesStore = State(initialValue: preferences)
        _matchStore = State(initialValue: MatchStore())
        _sourcesStore = State(initialValue: SourcesStore(
            library: SourceLibrary(secrets: KeychainSecretStore()), loading: LiveSourceLoading(),
            refreshIntervals: { preferences.preferences.refreshIntervals }))
    }

    var body: some Scene {
        WindowGroup {
            #if DEBUG
            if TVSurfaceSpikeArgument.requested {
                // Spike harness: only the exact credential-free loopback fixture plays; an invalid value shows an inert
                // screen and never falls through to live ESPN/IPTV startup (the existing tree and its `.task` are skipped).
                if let spike = TVSurfaceSpikeArgument.value {
                    // One surface on the `.games` path (Task 6), or four engine instances on `.multiview` (Task 9).
                    if spike.tiles == TVSurfaceSpikeGridView.tileCount {
                        TVSurfaceSpikeGridView(url: spike.url)
                    } else {
                        TVSurfaceSpikeView(url: spike.url)
                    }
                } else {
                    Text("Invalid -SpotterSurfaceSpike value").font(.title)
                }
            } else {
                mainContent
            }
            #else
            mainContent
            #endif
        }
    }

    @ViewBuilder private var mainContent: some View {
        Group {
            if DemoContentArgument.isUnitTestHost {
                // Test host: nothing renders, no tasks, engines, runtime, observers or logos.
                Color.clear
            } else {
                TVRootView()
                    .modifier(MatchingDriver(isEnabled: !isDemo))
                    .modifier(PlaybackDriver(isEnabled: !isDemo))
                    .preferredColorScheme(preferencesStore.preferences.appearance.colorScheme)
                    .environment(scheduleStore)
                    .environment(preferencesStore)
                    .environment(sourcesStore)
                    .environment(matchStore)
                    .environment(playbackCoordinator)
                    .environment(\.channelLogoCache, channelLogoCache)
                    .onChange(of: scenePhase) { _, phase in
                        guard !isDemo else { return }
                        Task {
                            await scheduleStore.handleScenePhase(phase)
                            await sourcesStore.handleScenePhase(phase)
                        }
                    }
                    .onChange(of: preferencesStore.preferences.refreshIntervals) { _, _ in
                        guard !isDemo else { return }
                        let phase = scenePhase
                        Task { await sourcesStore.refreshIntervalsDidChange(in: phase) }
                    }
                    .task {
                        // Demo content stays exactly as seeded: no loading, no network.
                        guard !isDemo else { return }
                        playbackCoordinator.start()
                        await preferencesStore.load()
                        await matchStore.load()
                        async let schedule: Void = scheduleStore.start()
                        async let sources: Void = sourcesStore.start()
                        _ = await (schedule, sources)
                    }
            }
        }
    }
}

/// The inert coordinator the test host uses (DEBUG builds only); release builds never take that path.
@MainActor
private func previewCoordinator() -> PlaybackCoordinator {
    #if DEBUG
    PlaybackCoordinator.preview()
    #else
    PlaybackCoordinator(runtime: PlaybackRuntime.live())
    #endif
}
