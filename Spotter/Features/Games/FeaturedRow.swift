import SwiftUI
import SpotterModels

struct FeaturedRow: View {
    let games: [Game]
    let preferences: Preferences

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Featured")
                .font(.title3.bold())
                .padding(.horizontal)
            ScrollView(.horizontal) {
                LazyHStack(spacing: 12) {
                    ForEach(games) { game in
                        HeroGameCard(game: game, isFavorite: game.involvesFavorite(in: preferences))
                    }
                }
            }
            .scrollIndicators(.hidden)
            .contentMargins(.horizontal, 16, for: .scrollContent)
        }
    }
}
