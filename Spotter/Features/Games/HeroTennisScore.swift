import SwiftUI
import SpotterModels

/// A Featured card's tennis score. It reserves a team column's height, so the card matches its neighbors.
struct HeroTennisScore: View {
    let game: Game
    let score: TennisCardScore
    let logoSize: CGFloat
    var font: Font = .headline

    var body: some View {
        ZStack {
            HeroTeamColumn(competitor: game.away)
                .fixedSize()
                .frame(width: 0)
                .hidden()
            TennisScoreGrid(game: game, score: score, logoSize: logoSize, nameFont: font, scoreFont: font) { _ in
                EmptyView()
            }
        }
    }
}
