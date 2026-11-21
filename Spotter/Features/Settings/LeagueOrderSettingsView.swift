import SpotterFeed
import SwiftUI

struct LeagueOrderSettingsView: View {
    @Environment(PreferencesStore.self) private var preferencesStore
    @Environment(ScheduleStore.self) private var scheduleStore

    var body: some View {
        let leagues = SettingsCatalog.orderedLeagues(games: scheduleStore.games, preferences: preferencesStore.preferences)
        List {
            if !leagues.isEmpty {
                Section {
                    ForEach(leagues) { league in
                        Text(league.name)
                    }
                    .onMove {
                        SettingsEditActions.moveLeagues(
                            fromOffsets: $0, toOffset: $1, games: scheduleStore.games, store: preferencesStore)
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
        .toolbar {
            if !leagues.isEmpty { EditButton() }
        }
    }
}

#if DEBUG
#Preview("Populated") {
    NavigationStack { LeagueOrderSettingsView() }
        .environment(PreviewData.preferencesStore())
        .environment(PreviewData.scheduleStore())
}

#Preview("Empty") {
    NavigationStack { LeagueOrderSettingsView() }
        .environment(PreviewData.preferencesStore())
        .environment(ScheduleStore(previewGames: []))
}
#endif
