import SpotterFeed
import SwiftUI

/// Hidden leagues with a bordered Unhide button per row (the phone's borderless button gives no TV focus indication).
struct TVHiddenLeaguesSettingsView: View {
    @Environment(PreferencesStore.self) private var preferencesStore
    @Environment(ScheduleStore.self) private var scheduleStore

    var tabBarFade: TVTabBarFadeController? = nil
    @FocusState private var firstRowFocused: Bool

    var body: some View {
        let hidden = SettingsCatalog.hiddenLeagues(games: scheduleStore.games, preferences: preferencesStore.preferences)
        TVSettingsColumn {
            ForEach(Array(hidden.enumerated()), id: \.element.id) { index, league in
                HStack {
                    Text(league.name)
                        .accessibilityIdentifier("hidden-row.\(index)")
                    Spacer()
                    Group {
                        if index == 0 {
                            Button("Unhide") {
                                SettingsEditActions.unhideLeague(league.id, store: preferencesStore)
                            }
                            .buttonStyle(.bordered)
                            .fixedSize()
                            .accessibilityLabel("Unhide \(league.name)")
                            .focused($firstRowFocused)
                        } else {
                            Button("Unhide") {
                                SettingsEditActions.unhideLeague(league.id, store: preferencesStore)
                            }
                            .buttonStyle(.bordered)
                            .fixedSize()
                            .accessibilityLabel("Unhide \(league.name)")
                        }
                    }
                }
            }
        }
        .overlay {
            if hidden.isEmpty {
                // Focusable so the empty detail takes focus on entry (Menu then pops instead
                // of exiting the app); absent entirely when rows exist.
                ContentUnavailableView("No hidden leagues", systemImage: "eye")
                    .focusable()
            }
        }
        .onChange(of: firstRowFocused) { _, focused in
            // First-row focus completes the scroll to the very top (see controller).
            if focused { tabBarFade?.scrollToTop() }
        }
    }
}
