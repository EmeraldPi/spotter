import SpotterModels
import SwiftUI

struct FavoritesSettingsView: View {
    @Environment(PreferencesStore.self) private var preferencesStore

    var body: some View {
        List {
            ForEach(preferencesStore.preferences.favoriteTeams) { team in
                VStack(alignment: .leading) {
                    Text(team.displayName)
                    Text(team.key.leagueID).font(.caption).foregroundStyle(.secondary)
                }
                .accessibilityElement(children: .combine)
            }
            .onMove { SettingsEditActions.moveFavorites(fromOffsets: $0, toOffset: $1, store: preferencesStore) }
            .onDelete { SettingsEditActions.removeFavorites(at: $0, store: preferencesStore) }
        }
        .overlay {
            if preferencesStore.preferences.favoriteTeams.isEmpty {
                ContentUnavailableView(
                    "No favorite teams", systemImage: "star",
                    description: Text("Star a team on a game page or in Search."))
            }
        }
        .navigationTitle("Favorite Teams")
        .toolbar {
            if !preferencesStore.preferences.favoriteTeams.isEmpty { EditButton() }
        }
    }
}

#if DEBUG
#Preview("Populated") {
    NavigationStack { FavoritesSettingsView() }
        .environment(PreviewData.preferencesStore(PreviewData.preferences))
}

#Preview("Empty") {
    NavigationStack { FavoritesSettingsView() }
        .environment(PreviewData.preferencesStore())
}
#endif
