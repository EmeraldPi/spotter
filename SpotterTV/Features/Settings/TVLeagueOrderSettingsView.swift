import SpotterFeed
import SwiftUI

/// League order with Move Up / Move Down per row (no drag on TV), routed through the shared identity seam so absent saved IDs
/// survive and an edge press never freezes the automatic order.
struct TVLeagueOrderSettingsView: View {
    @Environment(PreferencesStore.self) private var preferencesStore
    @Environment(ScheduleStore.self) private var scheduleStore

    var tabBarFade: TVTabBarFadeController? = nil
    @FocusState private var firstRowFocused: Bool

    var body: some View {
        let leagues = SettingsCatalog.orderedLeagues(games: scheduleStore.games, preferences: preferencesStore.preferences)
        TVSettingsColumn {
            if !leagues.isEmpty {
                Text("This sets the order of leagues on Games. Until you move a league, the order stays automatic: busiest leagues first.")
                    .frame(maxWidth: .infinity, alignment: .leading)
                ForEach(Array(leagues.enumerated()), id: \.element.id) { index, league in
                    HStack {
                        Text(league.name)
                            .accessibilityIdentifier("league-row.\(index)")
                        Spacer()
                        Group {
                            if index == 0 {
                                TVReorderButtons(index: index, count: leagues.count, name: league.name) { direction in
                                    guard let move = TVReorderStep.move(index, direction, count: leagues.count) else { return }
                                    SettingsEditActions.moveLeagues(
                                        fromOffsets: move.source, toOffset: move.destination, games: scheduleStore.games,
                                        store: preferencesStore)
                                }
                                .focused($firstRowFocused)
                            } else {
                                TVReorderButtons(index: index, count: leagues.count, name: league.name) { direction in
                                    guard let move = TVReorderStep.move(index, direction, count: leagues.count) else { return }
                                    SettingsEditActions.moveLeagues(
                                        fromOffsets: move.source, toOffset: move.destination, games: scheduleStore.games,
                                        store: preferencesStore)
                                }
                            }
                        }
                    }
                }
            }
        }
        .overlay {
            if leagues.isEmpty {
                // Focusable so the empty detail takes focus on entry (Menu then pops instead
                // of exiting the app); absent entirely when rows exist.
                ContentUnavailableView("No leagues yet", systemImage: "list.number")
                    .focusable()
            }
        }
        .onChange(of: firstRowFocused) { _, focused in
            // First-row focus completes the scroll to the very top (see controller).
            if focused { tabBarFade?.scrollToTop() }
        }
    }
}
