import SwiftUI
import Storage

@main
struct SpotterApp: App {
    @State private var scheduleStore: ScheduleStore
    @State private var preferencesStore: PreferencesStore
    @State private var matchStore: MatchStore
    @State private var sourcesStore: SourcesStore
    @State private var syncCoordinator: SyncCoordinator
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
            let demoPreferences = PreviewData.preferencesStore(
                InitialPhase5Argument.value.map(Phase5PreviewData.preferences(for:)) ?? PreviewData.preferences)
            let demoMatches = PreviewData.matchStore()
            let demoSources = PreviewData.demoSourcesStore()
            _preferencesStore = State(initialValue: demoPreferences)
            _matchStore = State(initialValue: demoMatches)
            _sourcesStore = State(initialValue: demoSources)
            // Demo content never touches iCloud: an inert coordinator over an in-memory cloud.
            _syncCoordinator = State(initialValue: SyncCoordinator.disabled(
                preferences: demoPreferences, sources: demoSources, matches: demoMatches))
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
        let matches = MatchStore()
        // The production Keychain makes per-source secrets iCloud-synchronizable (`.sourcesOnly`); the unit-test
        // host keeps today's device-only items and an inert coordinator.
        let isTestHost = DemoContentArgument.isUnitTestHost
        let keychain = KeychainSecretStore(policy: isTestHost ? .never : .sourcesOnly)
        let library = SourceLibrary(secrets: keychain)
        let sources = SourcesStore(
            library: library, loading: LiveSourceLoading(),
            refreshIntervals: { preferences.preferences.refreshIntervals })
        _preferencesStore = State(initialValue: preferences)
        _matchStore = State(initialValue: matches)
        _sourcesStore = State(initialValue: sources)
        _syncCoordinator = State(initialValue: isTestHost
            ? SyncCoordinator.disabled(preferences: preferences, sources: sources, matches: matches)
            : SyncCoordinator.live(
                preferences: preferences, sources: sources, matches: matches, keychain: keychain, library: library))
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
                .environment(syncCoordinator)
                .environment(matchStore)
                .environment(playbackCoordinator)
                .environment(\.channelLogoCache, channelLogoCache)
                .onChange(of: scenePhase) { _, phase in
                    guard !isDemo else { return }
                    Task {
                        await scheduleStore.handleScenePhase(phase)
                        await sourcesStore.handleScenePhase(phase)
                        await syncCoordinator.handleScenePhase(phase)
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
                    // A live coordinator installs the credential gate after its engine starts; until it has its verdict the
                    // sources store builds no provider request (it waits, in the background: launch is never delayed).
                    if !syncCoordinator.isInert { sourcesStore.expectCredentialGate() }
                    async let schedule: Void = scheduleStore.start()
                    async let sources: Void = sourcesStore.start()
                    // Sync starts once all three stores have loaded (it waits for the sources store itself), without
                    // waiting for the first channel downloads.
                    await syncCoordinator.start()
                    sourcesStore.stopExpectingCredentialGate()  // started: the gate is installed (or never will be)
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
