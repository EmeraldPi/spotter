import SwiftUI
import Storage

@main
struct SpotterApp: App {
    @State private var scheduleStore = ScheduleStore()
    @State private var preferencesStore = PreferencesStore()
    @State private var sourcesStore = SourcesStore(
        library: SourceLibrary(secrets: KeychainSecretStore()), loading: LiveSourceLoading())
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            RootTabView()
                .preferredColorScheme(.dark)
                .environment(scheduleStore)
                .environment(preferencesStore)
                .environment(sourcesStore)
                .task {
                    await preferencesStore.load()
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
