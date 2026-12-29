import SpotterModels
import SwiftUI

/// Favorite teams with Move Up / Move Down / Remove per row (no drag on TV). Edits go through the shared identity seam.
struct TVFavoritesSettingsView: View {
    @Environment(PreferencesStore.self) private var preferencesStore

    var tabBarFade: TVTabBarFadeController? = nil
    @FocusState private var firstRowFocused: Bool

    var body: some View {
        let teams = preferencesStore.preferences.favoriteTeams
        TVSettingsColumn {
            ForEach(Array(teams.enumerated()), id: \.element.id) { index, team in
                HStack {
                    VStack(alignment: .leading) {
                        Text(team.displayName)
                        Text(team.key.leagueID).font(.caption).foregroundStyle(.secondary)
                    }
                    .accessibilityElement(children: .combine)
                    .accessibilityIdentifier("favorite-row.\(index)")
                    Spacer()
                    Group {
                        if index == 0 {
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
                                .focused($firstRowFocused)
                        } else {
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
            }
        }
        .overlay {
            if teams.isEmpty {
                // Focusable so the empty detail takes focus on entry (Menu then pops instead
                // of exiting the app); absent entirely when rows exist.
                ContentUnavailableView(
                    "No favorite teams", systemImage: "star",
                    description: Text("Star a team on a game page or in Search."))
                    .focusable()
            }
        }
        .onChange(of: firstRowFocused) { _, focused in
            // First-row focus completes the scroll to the very top (see controller).
            if focused { tabBarFade?.scrollToTop() }
        }
    }
}
