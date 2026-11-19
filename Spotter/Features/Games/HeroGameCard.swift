import SwiftUI
import SpotterModels

struct HeroGameCard: View {
    let game: Game
    let isFavorite: Bool

    var body: some View {
        NavigationLink(value: GameRoute.game(id: game.id)) {
            VStack(spacing: 14) {
                HStack {
                    Text(metaText)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.white.opacity(0.85))
                    if isFavorite {
                        Image(systemName: "star.fill")
                            .font(.caption)
                            .foregroundStyle(.yellow)
                    }
                    Spacer()
                    if game.isLive {
                        LiveBadge(text: game.status.shortDetail)
                    }
                }
                HStack {
                    HeroTeamColumn(competitor: game.away)
                    Spacer()
                    GameScoreOrTimeView(game: game, scoreFont: .title, timeFont: .title3)
                    Spacer()
                    HeroTeamColumn(competitor: game.home)
                }
                if !game.isLive && game.status.state == .final {
                    Text(game.status.shortDetail)
                        .font(.caption)
                        .foregroundStyle(.white.opacity(0.8))
                }
            }
            .padding(16)
            .frame(width: 320)
            .background(TeamColor.gradient(for: game), in: .rect(cornerRadius: 22))
            .foregroundStyle(.white)
        }
        .buttonStyle(.plain)
        .gameContextMenu(for: game)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(game.accessibilitySummary + (isFavorite ? ", favorite team" : ""))
    }

    private var metaText: String {
        [game.league.abbreviation, game.nationalBroadcasts.first?.shortName].compactMap { $0 }.joined(separator: " · ")
    }

}
