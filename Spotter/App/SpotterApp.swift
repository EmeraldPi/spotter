import SwiftUI

@main
struct SpotterApp: App {
    @State private var scheduleStore = ScheduleStore()
    @State private var preferencesStore = PreferencesStore()
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            RootTabView()
                .preferredColorScheme(.dark)
                .environment(scheduleStore)
                .environment(preferencesStore)
                .task {
                    await preferencesStore.load()
                    await scheduleStore.start()
                }
        }
        .onChange(of: scenePhase) { _, phase in
            Task { await scheduleStore.handleScenePhase(phase) }
        }
    }
}
