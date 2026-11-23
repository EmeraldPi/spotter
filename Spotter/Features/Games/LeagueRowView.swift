import SwiftUI
import SpotterFeed

struct LeagueRowView: View {
    let row: LeagueRow
    @Environment(PreferencesStore.self) private var preferencesStore

    static func accessibilityLabel(leagueName: String, gameCount: Int) -> String {
        "\(leagueName), \(gameCount) \(gameCount == 1 ? "game" : "games")"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            NavigationLink(value: GameRoute.league(id: row.id)) {
                HStack(spacing: 4) {
                    Text("\(row.league.abbreviation) · ").bold()
                    Text("^[\(row.games.count) game](inflect: true)")
                    Image(systemName: "chevron.right")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(.secondary)
                    Spacer()
                }
                .font(.title3)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .padding(.horizontal)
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
                LazyHStack(spacing: 12) {
                    ForEach(row.games) { game in
                        CompactGameCard(game: game)
                            .frame(width: 220)
                    }
                }
            }
            .scrollIndicators(.hidden)
            .contentMargins(.horizontal, 16, for: .scrollContent)
        }
    }
}
