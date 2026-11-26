import SpotterFeed
import SwiftUI

/// League order with Move Up / Move Down per row (no drag on TV), routed through the shared identity seam so absent saved IDs
/// survive and an edge press never freezes the automatic order.
struct TVLeagueOrderSettingsView: View {
    @Environment(PreferencesStore.self) private var preferencesStore
    @Environment(ScheduleStore.self) private var scheduleStore

    var body: some View {
        let leagues = SettingsCatalog.orderedLeagues(games: scheduleStore.games, preferences: preferencesStore.preferences)
        List {
            if !leagues.isEmpty {
                Section {
                    ForEach(Array(leagues.enumerated()), id: \.element.id) { index, league in
                        HStack {
                            Text(league.name)
                                .accessibilityIdentifier("league-row.\(index)")
                            Spacer()
                            TVReorderButtons(index: index, count: leagues.count, name: league.name) { direction in
                                guard let move = TVReorderStep.move(index, direction, count: leagues.count) else { return }
                                SettingsEditActions.moveLeagues(
                                    fromOffsets: move.source, toOffset: move.destination, games: scheduleStore.games,
                                    store: preferencesStore)
                            }
                        }
                    }
                } footer: {
                    Text("This sets the order of leagues on Games. Until you move a league, the order stays automatic: busiest leagues first.")
                }
            }
        }
        .overlay {
            if leagues.isEmpty {
                ContentUnavailableView("No leagues yet", systemImage: "list.number")
            }
        }
        .navigationTitle("League Order")
    }
}
