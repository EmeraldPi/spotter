import SwiftUI
import SpotterModels

/// The compact card's tennis layout at a larger size: one row per player, one column per set.
/// VoiceOver reads the whole result once, on the first row. `accessory` adds a last column (the favorite button on a game page).
struct TennisScoreGrid<Accessory: View>: View {
    let game: Game
    let score: TennisCardScore
    let logoSize: CGFloat
    let nameFont: Font
    let scoreFont: Font
    @ViewBuilder let accessory: (Competitor) -> Accessory

    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        if typeSize.isAccessibilitySize {
            // Names and sets don't fit side by side at these sizes: each player's sets go under the name.
            VStack(alignment: .leading, spacing: 12) {
                stackedRow(.away, game.away)
                stackedRow(.home, game.home)
            }
        } else {
            Grid(horizontalSpacing: score.sets.count > 3 ? 8 : 12, verticalSpacing: 8) {
                GridRow { cells(.away, game.away) }
                GridRow { cells(.home, game.home) }
            }
        }
    }

    private func stackedRow(_ player: TennisCardScore.Column.Player, _ competitor: Competitor) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                name(player, competitor)
                accessory(competitor)
            }
            HStack(spacing: 12) { sets(player) }
        }
    }

    @ViewBuilder private func cells(_ player: TennisCardScore.Column.Player, _ competitor: Competitor) -> some View {
        name(player, competitor)
        sets(player)
        accessory(competitor)
    }

    private func name(_ player: TennisCardScore.Column.Player, _ competitor: Competitor) -> some View {
        CompactTeamLine(competitor: competitor, showsScore: false, logoSize: logoSize, nameFont: nameFont)
            .minimumScaleFactor(0.7)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(score.summary)
            .accessibilityHidden(player == .home)
    }

    @ViewBuilder private func sets(_ player: TennisCardScore.Column.Player) -> some View {
        if score.sets.isEmpty {
            Text("–").font(scoreFont).foregroundStyle(.secondary).accessibilityHidden(true)
        }
        ForEach(score.sets.indices, id: \.self) { index in
            let set = score.sets[index]
            let games = player == .away ? set.away : set.home
            TennisSetCell(games: games, won: set.winner == player, tie: set.winner == player ? nil : set.tie)
                .font(scoreFont.monospacedDigit())
                .foregroundStyle(score.activeSet == index + 1 ? .primary : .secondary)
                .fixedSize()
                .gridColumnAlignment(.leading)
                .accessibilityHidden(true)
        }
    }
}
