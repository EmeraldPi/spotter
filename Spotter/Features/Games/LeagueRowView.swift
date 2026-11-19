import SwiftUI
import SpotterFeed

struct LeagueRowView: View {
    let row: LeagueRow
    @Environment(PreferencesStore.self) private var preferencesStore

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
            .accessibilityLabel("\(row.league.name), \(row.games.count) games")
            .accessibilityAddTraits(.isHeader)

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
