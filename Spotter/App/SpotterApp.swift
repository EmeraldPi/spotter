import SwiftUI
import Storage

@main
struct SpotterApp: App {
    @State private var scheduleStore = ScheduleStore()
    @State private var preferencesStore = PreferencesStore()
    @State private var matchStore = MatchStore()
    @State private var sourcesStore = SourcesStore(
        library: SourceLibrary(secrets: KeychainSecretStore()), loading: LiveSourceLoading())
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            RootTabView()
                .modifier(MatchingDriver())
                .preferredColorScheme(.dark)
                .environment(scheduleStore)
                .environment(preferencesStore)
                .environment(sourcesStore)
                .environment(matchStore)
                .task {
                    await preferencesStore.load()
                    await matchStore.load()
                    async let schedule: Void = scheduleStore.start()
                    async let sources: Void = sourcesStore.start()
                    _ = await (schedule, sources)
                }
        }
        .onChange(of: scenePhase) { _, phase in
            Task {
                await scheduleStore.handleScenePhase(phase)
                await sourcesStore.handleScenePhase(phase)
            }
        }
    }
}
