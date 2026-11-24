import SwiftUI
import SpotterModels

struct TVHeroGameCard: View {
    let game: Game
    let isFavorite: Bool
    static let width: CGFloat = 560

    @Environment(MatchStore.self) private var matchStore
    @Environment(SourcesStore.self) private var sourcesStore

    var body: some View {
        NavigationLink(value: GameRoute.game(id: game.id)) {
            VStack(spacing: 14) {
                HStack {
                    HStack(spacing: 4) {
                        Text(metaText)
                        StreamCountLabel(game: game, style: .hero)
                    }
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
            .padding(24)
            .frame(width: Self.width)
            .background(TeamColor.gradient(for: game), in: .rect(cornerRadius: 22))
            .foregroundStyle(.white)
            // The gradient is always dark: logos and fallback badges inside it use the dark appearance.
            .environment(\.colorScheme, .dark)
        }
        .buttonStyle(.card)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(game.accessibilitySummary + (isFavorite ? ", favorite team" : "") + streamsSuffix)
        .accessibilityIdentifier("hero.\(game.id)")
        .gameContextMenu(for: game)
    }

    private var streamsSuffix: String {
        StreamCountLabel.visibleCount(for: game, matchStore: matchStore, sourcesStore: sourcesStore)
            .flatMap { StreamCountLabel.text(count: $0) }.map { ", \($0)" } ?? ""
    }

    private var metaText: String {
        [game.league.abbreviation, game.nationalBroadcasts.first?.shortName].compactMap { $0 }.joined(separator: " · ")
    }
}
