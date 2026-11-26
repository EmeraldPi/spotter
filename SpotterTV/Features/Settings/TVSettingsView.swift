import SwiftUI

/// The Settings tab on tvOS: the phone's single typed stack and sections, with the TV refresh controls and TV list screens.
/// About, Diagnostics, disclosures and licenses are TV screens too (Task 14); until then they are placeholders.
struct TVSettingsView: View {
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
                TVAppearanceSection()
                TVRefreshIntervalsSection()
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
                case .favorites: TVFavoritesSettingsView()
                case .hiddenLeagues: TVHiddenLeaguesSettingsView()
                case .leagueOrder: TVLeagueOrderSettingsView()
                case .about: TVPendingTabView(title: "About")
                case .diagnostics: TVPendingTabView(title: "Diagnostics")
                case .disclosure: TVPendingTabView(title: "Open-Source Component")
                case .license: TVPendingTabView(title: "License")
                }
            }
        }
    }
}
