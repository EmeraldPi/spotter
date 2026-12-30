import SwiftUI

struct SettingsView: View {
    @Environment(PreferencesStore.self) private var preferencesStore
    @State private var path: [SettingsRoute] = []

    #if DEBUG
    /// Demo only: starts with routes already pushed. Absent in Release builds.
    init(initialPath: [SettingsRoute] = []) {
        _path = State(initialValue: initialPath)
    }
    #endif

    private var demoSync: SyncSettingsSnapshot? {
        #if DEBUG
        SyncDemoArgument.value.map(SyncPreviewData.snapshot(for:))
        #else
        nil
        #endif
    }

    var body: some View {
        NavigationStack(path: $path) {
            // The proxy exists only for the DEBUG sync demo (scrolls the iCloud section into view at launch); in
            // Release nothing uses it, and the reader adds no behavior.
            ScrollViewReader { proxy in
            List {
                Section("Games") {
                    NavigationLink(value: SettingsRoute.favorites) {
                        Label("Favorite Teams", systemImage: "star")
                    }
                    NavigationLink(value: SettingsRoute.leagueOrder) {
                        Label("League Order", systemImage: "list.number")
                    }
                    NavigationLink(value: SettingsRoute.hiddenLeagues) {
                        Label("Hidden Leagues", systemImage: "eye.slash")
                    }
                }
                AppearanceSettingsSection()
                RefreshIntervalsSettingsSection()
                SyncSettingsSection(demo: demoSync)
                    .id("icloud")
                Section {
                    NavigationLink(value: SettingsRoute.about) {
                        Label("About", systemImage: "info.circle")
                    }
                    NavigationLink(value: SettingsRoute.diagnostics) {
                        Label("Diagnostics", systemImage: "waveform.path.ecg")
                    }
                    NavigationLink(value: SettingsRoute.syncDiagnostics) {
                        Label("Sync Diagnostics", systemImage: "arrow.triangle.2.circlepath")
                    }
                }
                if let problem = preferencesStore.saveProblem {
                    Section {
                        Text(problem).foregroundStyle(.red)
                    }
                }
            }
            #if DEBUG
            .onAppear { if SyncDemoArgument.value != nil { proxy.scrollTo("icloud", anchor: .top) } }
            #endif
            }
            .navigationTitle("Settings")
            .navigationDestination(for: SettingsRoute.self) { route in
                switch route {
                case .favorites: FavoritesSettingsView()
                case .hiddenLeagues: HiddenLeaguesSettingsView()
                case .leagueOrder: LeagueOrderSettingsView()
                case .about: AboutView()
                case .diagnostics: ScheduleDiagnosticsView()
                case .diagnosticFeed(let feed): ScheduleDiagnosticFeedView(feed: feed)
                case .diagnosticLog: ScheduleDiagnosticLogView()
                case .syncDiagnostics: SyncDiagnosticsView()
                case .disclosure(let id): DisclosureRouteView(id: id)
                case .license(let resource): LicenseTextView(resource: resource)
                }
            }
        }
    }
}

#if DEBUG
#Preview {
    SettingsView()
        .environment(PreviewData.preferencesStore(PreviewData.preferences))
}
#endif
