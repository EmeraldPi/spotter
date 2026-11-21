import SwiftUI

struct SettingsView: View {
    @Environment(PreferencesStore.self) private var preferencesStore

    var body: some View {
        NavigationStack {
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
                }
            }
        }
    }
}

#Preview {
    SettingsView()
        .environment(PreviewData.preferencesStore(PreviewData.preferences))
}
