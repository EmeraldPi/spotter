import SwiftUI
import SpotterModels

struct TVFeaturedRow: View {
    let games: [Game]
    let preferences: Preferences
    var staleLiveGameIDs: Set<String> = []

    @Environment(\.staleLiveGameIDs) private var inheritedStaleLiveGameIDs

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Featured")
                .font(.title3.bold())
                .padding(.horizontal, 80)
            ScrollView(.horizontal) {
                LazyHStack(spacing: 40) {
                    ForEach(games) { game in
                        TVHeroGameCard(game: game, isFavorite: game.involvesFavorite(in: preferences))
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
