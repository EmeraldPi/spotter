import SpotterFeed
import SwiftUI

/// Hidden leagues with a bordered Unhide button per row (the phone's borderless button gives no TV focus indication).
struct TVHiddenLeaguesSettingsView: View {
    @Environment(PreferencesStore.self) private var preferencesStore
    @Environment(ScheduleStore.self) private var scheduleStore

    var body: some View {
        let hidden = SettingsCatalog.hiddenLeagues(games: scheduleStore.games, preferences: preferencesStore.preferences)
        List {
            ForEach(Array(hidden.enumerated()), id: \.element.id) { index, league in
                HStack {
                    Text(league.name)
                        .accessibilityIdentifier("hidden-row.\(index)")
                    Spacer()
                    Button("Unhide") {
                        SettingsEditActions.unhideLeague(league.id, store: preferencesStore)
                    }
                    .buttonStyle(.bordered)
                    .accessibilityLabel("Unhide \(league.name)")
                }
            }
        }
        .overlay {
            if hidden.isEmpty {
                ContentUnavailableView("No hidden leagues", systemImage: "eye")
            }
        }
        .navigationTitle("Hidden Leagues")
    }
}
