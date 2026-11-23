import SwiftUI
import SpotterFeed

struct LeagueRowView: View {
    let row: LeagueRow
    @Environment(PreferencesStore.self) private var preferencesStore
    @Environment(\.dynamicTypeSize) private var typeSize
    @ScaledMetric(relativeTo: .body) private var cardWidth = FeedCardLayout.compactBaseWidth

    static func accessibilityLabel(leagueName: String, gameCount: Int) -> String {
        "\(leagueName), \(gameCount) \(gameCount == 1 ? "game" : "games")"
    }

    /// At accessibility sizes the league and count stack, so neither word breaks across lines.
    private var titleLayout: AnyLayout {
        typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 0)) : AnyLayout(HStackLayout(spacing: 4))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            NavigationLink(value: GameRoute.league(id: row.id)) {
                HStack(spacing: 4) {
                    titleLayout {
                        Text(typeSize.isAccessibilitySize ? row.league.abbreviation : "\(row.league.abbreviation) · ").bold()
                        Text("^[\(row.games.count) game](inflect: true)")
                    }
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
                            .containerRelativeFrame(.horizontal) { length, _ in
                                FeedCardLayout.width(scaled: cardWidth, available: length)
                            }
                    }
                }
            }
            .scrollIndicators(.hidden)
            .contentMargins(.horizontal, 16, for: .scrollContent)
        }
    }
}
