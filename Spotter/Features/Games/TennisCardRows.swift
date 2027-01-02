import SwiftUI
import SpotterModels

struct TennisCardRows: View {
    let game: Game
    let score: TennisCardScore
    let awayFavorite: Bool
    let homeFavorite: Bool

    var body: some View {
        HStack(spacing: score.sets.count > 3 ? 4 : 8) {
            VStack(spacing: 8) {
                CompactTeamLine(competitor: game.away, showsScore: false, isFavorite: awayFavorite)
                CompactTeamLine(competitor: game.home, showsScore: false, isFavorite: homeFavorite)
            }
            if score.sets.isEmpty {
                VStack(spacing: 8) {
                    Text("–").frame(minHeight: 22)
                    Text("–").frame(minHeight: 22)
                }
                .foregroundStyle(.secondary)
            }
            ForEach(score.sets.indices, id: \.self) { index in
                let set = score.sets[index]
                let active = score.activeSet == index + 1
                VStack(alignment: .leading, spacing: 8) {
                    TennisSetCell(games: set.away, won: set.winner == .away, tie: set.away == 6 ? set.tie : nil)
                    TennisSetCell(games: set.home, won: set.winner == .home, tie: set.home == 6 ? set.tie : nil)
                }
                .foregroundStyle(active ? .primary : .secondary)
                .padding(.horizontal, 2)
                .layoutPriority(1)
            }
        }
        .font(.subheadline.monospacedDigit())
    }
}
