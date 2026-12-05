import SwiftUI

/// The Settings tab on tvOS: the phone's single typed stack and sections, with the TV refresh controls and TV list screens.
/// About, Diagnostics, disclosures and licenses are TV screens too.
struct TVSettingsView: View {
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
                TVAppearanceSection()
                TVRefreshIntervalsSection()
                TVSyncSection(demo: demoSync)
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
            .navigationTitle("Settings")
            .navigationDestination(for: SettingsRoute.self) { route in
                switch route {
                case .favorites: TVFavoritesSettingsView()
                case .hiddenLeagues: TVHiddenLeaguesSettingsView()
                case .leagueOrder: TVLeagueOrderSettingsView()
                case .about: TVAboutView()
                case .diagnostics: TVScheduleDiagnosticsView()
                case .syncDiagnostics: TVSyncDiagnosticsView()
                case .disclosure(let id): TVDisclosureRouteView(id: id)
                case .license(let resource): TVLicenseTextView(resource: resource)
                }
            }
        }
    }
}
