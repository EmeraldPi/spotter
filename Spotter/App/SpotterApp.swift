import SwiftUI
import Storage

@main
struct SpotterApp: App {
    @State private var scheduleStore: ScheduleStore
    @State private var preferencesStore: PreferencesStore
    @State private var matchStore: MatchStore
    @State private var sourcesStore: SourcesStore
    @State private var channelLogoCache = ChannelLogoCache()
    private let isDemo: Bool
    @Environment(\.scenePhase) private var scenePhase

    init() {
        #if DEBUG
        if DemoContentArgument.isEnabled {
            // Demo mode makes no ESPN schedule or IPTV requests (team logos still load).
            isDemo = true
            _scheduleStore = State(initialValue: PreviewData.scheduleStore())
            _preferencesStore = State(initialValue: PreviewData.preferencesStore(PreviewData.preferences))
            _matchStore = State(initialValue: PreviewData.matchStore())
            _sourcesStore = State(initialValue: PreviewData.demoSourcesStore())
            return
        }
        #endif
        isDemo = false
        _scheduleStore = State(initialValue: ScheduleStore())
        _preferencesStore = State(initialValue: PreferencesStore())
        _matchStore = State(initialValue: MatchStore())
        _sourcesStore = State(initialValue: SourcesStore(
            library: SourceLibrary(secrets: KeychainSecretStore()), loading: LiveSourceLoading()))
    }

    var body: some Scene {
        WindowGroup {
            if DemoContentArgument.isUnitTestHost {
                // Test host: nothing renders, no tasks, engines, runtime, observers or logos.
                Color.clear
            } else {
            RootTabView()
                .modifier(MatchingDriver(isEnabled: !isDemo))
                .preferredColorScheme(.dark)
                .environment(scheduleStore)
                .environment(preferencesStore)
                .environment(sourcesStore)
                .environment(matchStore)
                .environment(\.channelLogoCache, channelLogoCache)
                .onChange(of: scenePhase) { _, phase in
                    guard !isDemo else { return }
                    Task {
                        await scheduleStore.handleScenePhase(phase)
                        await sourcesStore.handleScenePhase(phase)
                    }
                }
                .task {
                    // Demo content stays exactly as seeded: no loading, no network.
                    guard !isDemo else { return }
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
