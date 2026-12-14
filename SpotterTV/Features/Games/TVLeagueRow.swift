import SwiftUI
import SpotterFeed

struct TVLeagueRow: View {
    let row: LeagueRow
    var staleLiveGameIDs: Set<String> = []
    @Environment(PreferencesStore.self) private var preferencesStore
    @Environment(\.staleLiveGameIDs) private var inheritedStaleLiveGameIDs

    static func accessibilityLabel(leagueName: String, gameCount: Int) -> String {
        "\(leagueName), \(gameCount) \(gameCount == 1 ? "game" : "games")"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            NavigationLink(value: GameRoute.league(id: row.id)) {
                HStack(spacing: 4) {
                    Text("\(row.league.abbreviation) · ").bold()
                    Text("^[\(row.games.count) game](inflect: true)")
                    Image(systemName: "chevron.right")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(.secondary)
                }
                .font(.title3)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .buttonStyle(.borderless)
            .padding(.horizontal, 80)
            .contextMenu {
                Button("Hide League", systemImage: "eye.slash", role: .destructive) {
                    preferencesStore.setHidden(true, leagueID: row.id)
                }
            }
            .accessibilityLabel(Self.accessibilityLabel(leagueName: row.league.name, gameCount: row.games.count))
            .accessibilityAddTraits(.isHeader)
            .accessibilityAction(named: "Hide League") {
                preferencesStore.setHidden(true, leagueID: row.id)
            }

            ScrollView(.horizontal) {
                LazyHStack(spacing: 40) {
                    ForEach(row.games) { game in
                        TVCompactGameCard(game: game)
                    }
                }
            }
            .scrollIndicators(.hidden)
            .scrollClipDisabled()
            .contentMargins(.horizontal, 80, for: .scrollContent)
        }
        .focusSection()
        .environment(\.staleLiveGameIDs, inheritedStaleLiveGameIDs.union(staleLiveGameIDs))
    }
}
