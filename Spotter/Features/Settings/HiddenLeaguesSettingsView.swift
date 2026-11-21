import SpotterFeed
import SpotterModels
import SwiftUI

struct HiddenLeaguesSettingsView: View {
    @Environment(PreferencesStore.self) private var preferencesStore
    @Environment(ScheduleStore.self) private var scheduleStore

    var body: some View {
        let hidden = SettingsCatalog.hiddenLeagues(games: scheduleStore.games, preferences: preferencesStore.preferences)
        List {
            ForEach(hidden) { league in
                HStack {
                    Text(league.name)
                    Spacer()
                    Button("Unhide") {
                        SettingsEditActions.unhideLeague(league.id, store: preferencesStore)
                    }
                    .buttonStyle(.borderless)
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

#if DEBUG
#Preview("Populated") {
    NavigationStack { HiddenLeaguesSettingsView() }
        .environment(PreviewData.preferencesStore(Preferences(hiddenLeagueIDs: ["absent/league", PreviewData.games[0].league.id])))
        .environment(PreviewData.scheduleStore())
}

#Preview("Empty") {
    NavigationStack { HiddenLeaguesSettingsView() }
        .environment(PreviewData.preferencesStore())
        .environment(PreviewData.scheduleStore())
}
#endif
