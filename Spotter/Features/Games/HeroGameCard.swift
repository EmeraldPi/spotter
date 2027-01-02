import SwiftUI
import SpotterModels

struct HeroGameCard: View {
    let game: Game
    let isFavorite: Bool

    @ScaledMetric(relativeTo: .body) private var scaledWidth = FeedCardLayout.heroBaseWidth
    @Environment(\.dynamicTypeSize) private var typeSize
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
                headerLayout {
                    metaLayout {
                        Text(metaText)
                        StreamCountLabel(game: game, style: .hero, showsSeparator: !typeSize.isAccessibilitySize)
                            .layoutPriority(1)
                    }
                    .font(.caption.weight(.semibold))
                    .lineLimit(typeSize.isAccessibilitySize ? nil : 1)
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
                    HeroTennisScore(game: game, score: tennis, logoSize: 30)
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
            .padding(16)
            .containerRelativeFrame(.horizontal) { length, _ in
                FeedCardLayout.width(scaled: scaledWidth, available: length)
            }
            .background(TeamColor.gradient(for: game), in: .rect(cornerRadius: 22))
            .foregroundStyle(.white)
            // The gradient is always dark: logos and fallback badges inside it use the dark appearance.
            .environment(\.colorScheme, .dark)
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(game.accessibilitySummary(at: presentationNow, isUpdateDelayed: isUpdateDelayed) + (isFavorite ? ", favorite team" : "") + streamsSuffix)
        .gameContextMenu(for: game)
    }

    /// At accessibility sizes the meta line stacks instead of breaking words one character per line.
    private var headerLayout: AnyLayout {
        typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 6)) : AnyLayout(HStackLayout())
    }

    private var metaLayout: AnyLayout {
        typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 2)) : AnyLayout(HStackLayout(spacing: 4))
    }

    private var streamsSuffix: String {
        StreamCountLabel.visibleCount(for: game, matchStore: matchStore, sourcesStore: sourcesStore)
            .flatMap { StreamCountLabel.text(count: $0) }.map { ", \($0)" } ?? ""
    }

    private var metaText: String {
        [game.league.abbreviation, game.nationalBroadcasts.first?.shortName].compactMap { $0 }.joined(separator: " · ")
    }

}
