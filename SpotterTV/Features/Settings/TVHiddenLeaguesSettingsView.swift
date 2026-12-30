import SpotterFeed
import SwiftUI

/// Hidden leagues with a bordered Unhide button per row (the phone's borderless button gives no TV focus indication).
struct TVHiddenLeaguesSettingsView: View {
    @Environment(PreferencesStore.self) private var preferencesStore
    @Environment(ScheduleStore.self) private var scheduleStore

    private static let hint = "To hide a league, press and hold its title on Games."

    var tabBarFade: TVTabBarFadeController? = nil
    @FocusState private var firstRowFocused: Bool

    var body: some View {
        let hidden = SettingsCatalog.hiddenLeagues(games: scheduleStore.games, preferences: preferencesStore.preferences)
        TVSettingsColumn {
            if !hidden.isEmpty {
                Text(Self.hint)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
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
                ContentUnavailableView("No hidden leagues", systemImage: "eye", description: Text(Self.hint))
                    .focusable()
            }
        }
        .onChange(of: firstRowFocused) { _, focused in
            // First-row focus completes the scroll to the very top (see controller).
            if focused { tabBarFade?.scrollToTop() }
        }
    }
}
