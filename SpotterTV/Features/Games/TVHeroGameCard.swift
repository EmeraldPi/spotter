import SwiftUI
import SpotterModels

struct TVHeroGameCard: View {
    let game: Game
    let isFavorite: Bool
    static let width: CGFloat = 560

    @Environment(\.staleLiveGameIDs) private var staleLiveGameIDs
    @Environment(\.feedNowForLiveCards) private var feedNow
    @Environment(MatchStore.self) private var matchStore
    @Environment(SourcesStore.self) private var sourcesStore

    private var presentationNow: Date { feedNow ?? .now }
    private var isUpdateDelayed: Bool { game.isUpdateDelayed(in: staleLiveGameIDs, at: presentationNow) }
    private var isEffectivelyLive: Bool { game.isEffectivelyLive(at: presentationNow, staleLiveGameIDs: staleLiveGameIDs) }

    var body: some View {
        let tennis = TennisCardScore(game, now: presentationNow, delayed: isUpdateDelayed)
        NavigationLink(value: GameRoute.game(id: game.id)) {
            VStack(spacing: 14) {
                HStack {
                    HStack(spacing: 4) {
                        Text(metaText)
                        StreamCountLabel(game: game, style: .hero)
                            .layoutPriority(1)
                    }
                    .font(.caption.weight(.semibold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                    .foregroundStyle(.white.opacity(0.85))
                    if isFavorite {
                        Image(systemName: "star.fill")
                            .font(.caption)
                            .foregroundStyle(.yellow)
                    }
                    Spacer()
                    HeroStatusSlot(game: game, isEffectivelyLive: isEffectivelyLive, isUpdateDelayed: isUpdateDelayed)
                        .layoutPriority(1)
                }
                if let tennis {
                    HeroTennisScore(game: game, score: tennis, logoSize: 40, font: .callout)
                } else {
                    HStack {
                        HeroTeamColumn(competitor: game.away)
                        Spacer()
                        GameScoreOrTimeView(game: game, scoreFont: .title, timeFont: .title3)
                        Spacer()
                        HeroTeamColumn(competitor: game.home)
                    }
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
        .accessibilityLabel(game.accessibilitySummary(at: presentationNow, isUpdateDelayed: isUpdateDelayed) + (isFavorite ? ", favorite team" : "") + streamsSuffix)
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
