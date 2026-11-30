import SwiftUI
import Storage

@main
struct SpotterApp: App {
    @State private var scheduleStore: ScheduleStore
    @State private var preferencesStore: PreferencesStore
    @State private var matchStore: MatchStore
    @State private var sourcesStore: SourcesStore
    @State private var channelLogoCache = ChannelLogoCache()
    @State private var playbackCoordinator: PlaybackCoordinator
    private let isDemo: Bool
    @Environment(\.scenePhase) private var scenePhase
    @UIApplicationDelegateAdaptor(SpotterAppDelegate.self) private var appDelegate

    init() {
        #if DEBUG
        if DemoContentArgument.isEnabled {
            // Demo mode makes no ESPN schedule or IPTV requests (team logos still load).
            isDemo = true
            _scheduleStore = State(initialValue: PreviewData.scheduleStore())
            // One shared root store, seeded by the Phase 5 scenario (system appearance otherwise).
            _preferencesStore = State(initialValue: PreviewData.preferencesStore(
                InitialPhase5Argument.value.map(Phase5PreviewData.preferences(for:)) ?? PreviewData.preferences))
            _matchStore = State(initialValue: PreviewData.matchStore())
            _sourcesStore = State(initialValue: PreviewData.demoSourcesStore())
            // Demo: fake engines and a no-op runtime; no production engine or audio session is ever created.
            // The preview coordinator bypasses channel validation, not the explicit enabled-source restriction.
            let coordinator = PlaybackCoordinator.preview(
                scenario: InitialPlaybackArgument.value, singlePolicy: .pictureInPicture)
            let playbackDemoActive = InitialPlaybackArgument.value != nil || InitialMultiviewArgument.value != nil
            coordinator.restrictSources(to: Phase5PreviewData.availableSourceIDs(playbackDemoActive: playbackDemoActive))
            _playbackCoordinator = State(initialValue: coordinator)
            return
        }
        #endif
        isDemo = false
        _playbackCoordinator = State(initialValue: DemoContentArgument.isUnitTestHost
            ? previewCoordinator() : PlaybackCoordinator(runtime: PlaybackRuntime.live(), singlePolicy: .pictureInPicture))
        // One preferences store serves the views and the source store's live refresh-interval reads.
        let preferences = PreferencesStore()
        _scheduleStore = State(initialValue: ScheduleStore())
        _preferencesStore = State(initialValue: preferences)
        _matchStore = State(initialValue: MatchStore())
        _sourcesStore = State(initialValue: SourcesStore(
            library: SourceLibrary(secrets: KeychainSecretStore()), loading: LiveSourceLoading(),
            refreshIntervals: { preferences.preferences.refreshIntervals }))
    }

    var body: some Scene {
        WindowGroup {
            if DemoContentArgument.isUnitTestHost {
                // Test host: nothing renders, no tasks, engines, runtime, observers or logos.
                Color.clear
            } else {
            RootTabView()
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
    PlaybackCoordinator(runtime: PlaybackRuntime.live(), singlePolicy: .pictureInPicture)
    #endif
}
