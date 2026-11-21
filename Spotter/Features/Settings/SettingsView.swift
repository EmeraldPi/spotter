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
                AppearanceSettingsSection()
                RefreshIntervalsSettingsSection()
                Section {
                    NavigationLink(value: SettingsRoute.about) {
                        Label("About", systemImage: "info.circle")
                    }
                    NavigationLink(value: SettingsRoute.diagnostics) {
                        Label("Diagnostics", systemImage: "waveform.path.ecg")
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
                case .favorites: FavoritesSettingsView()
                case .hiddenLeagues: HiddenLeaguesSettingsView()
                case .leagueOrder: LeagueOrderSettingsView()
                case .about: AboutView()
                case .diagnostics: ScheduleDiagnosticsView()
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
