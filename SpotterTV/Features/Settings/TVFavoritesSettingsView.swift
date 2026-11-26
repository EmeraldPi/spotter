import SpotterModels
import SwiftUI

/// Favorite teams with Move Up / Move Down / Remove per row (no drag on TV). Edits go through the shared identity seam.
struct TVFavoritesSettingsView: View {
    @Environment(PreferencesStore.self) private var preferencesStore

    var body: some View {
        let teams = preferencesStore.preferences.favoriteTeams
        List {
            ForEach(Array(teams.enumerated()), id: \.element.id) { index, team in
                HStack {
                    VStack(alignment: .leading) {
                        Text(team.displayName)
                        Text(team.key.leagueID).font(.caption).foregroundStyle(.secondary)
                    }
                    .accessibilityElement(children: .combine)
                    .accessibilityIdentifier("favorite-row.\(index)")
                    Spacer()
                    TVReorderButtons(
                        index: index, count: teams.count, name: team.displayName,
                        onMove: { direction in
                            guard let move = TVReorderStep.move(index, direction, count: teams.count) else { return }
                            SettingsEditActions.moveFavorites(
                                fromOffsets: move.source, toOffset: move.destination, store: preferencesStore)
                        },
                        onRemove: {
                            SettingsEditActions.removeFavorites(at: IndexSet(integer: index), store: preferencesStore)
                        })
                }
            }
        }
        .overlay {
            if teams.isEmpty {
                ContentUnavailableView(
                    "No favorite teams", systemImage: "star",
                    description: Text("Star a team on a game page or in Search."))
            }
        }
        .navigationTitle("Favorite Teams")
    }
}
