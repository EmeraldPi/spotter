import SwiftUI
import SpotterModels

struct TVCompactGameCard: View {
    let game: Game
    static let width: CGFloat = 400

    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.staleLiveGameIDs) private var staleLiveGameIDs
    @Environment(\.feedNowForLiveCards) private var feedNow
    @Environment(MatchStore.self) private var matchStore
    @Environment(SourcesStore.self) private var sourcesStore
    @Environment(PreferencesStore.self) private var preferencesStore

    private var presentationNow: Date { feedNow ?? .now }
    private var isUpdateDelayed: Bool { game.isUpdateDelayed(in: staleLiveGameIDs, at: presentationNow) }
    private var isEffectivelyLive: Bool { game.isEffectivelyLive(at: presentationNow, staleLiveGameIDs: staleLiveGameIDs) }

    var body: some View {
        let tennis = TennisCardScore(game, now: presentationNow, delayed: isUpdateDelayed)
        NavigationLink(value: GameRoute.game(id: game.id)) {
            VStack(alignment: .leading, spacing: 8) {
                let preferences = preferencesStore.preferences
                if let tennis {
                    TennisCardRows(game: game, score: tennis, awayFavorite: preferences.isFavorite(game.away.key),
                                   homeFavorite: preferences.isFavorite(game.home.key))
                } else {
                    CompactTeamLine(competitor: game.away, showsScore: game.showsScore, isFavorite: preferences.isFavorite(game.away.key))
                    CompactTeamLine(competitor: game.home, showsScore: game.showsScore, isFavorite: preferences.isFavorite(game.home.key))
                }
                HStack {
                    Text(tennis?.footer ?? footerText)
                        .foregroundStyle((tennis?.live ?? isEffectivelyLive) ? AnyShapeStyle(.red) : AnyShapeStyle(.secondary))
                    Spacer(minLength: 4)
                    StreamCountLabel(game: game, style: .compact)
                        .foregroundStyle(.secondary)
                        .labelStyle(.titleAndIcon)
                    if let broadcast = game.primaryBroadcastName {
                        Text(broadcast).foregroundStyle(.secondary)
                    }
                }
                .font(.caption)
                .lineLimit(FeedCardLayout.footerLineLimit(for: typeSize))
            }
            .padding(20)
            .frame(width: Self.width)
        }
        .buttonStyle(.card)
        .accessibilityElement(children: .combine)
        .accessibilityLabel((tennis?.summary ?? game.accessibilitySummary(at: presentationNow, isUpdateDelayed: isUpdateDelayed))
            + (game.involvesFavorite(in: preferencesStore.preferences) ? ", favorite team" : "") + streamsSuffix)
        .accessibilityIdentifier("card.\(game.id)")
        .gameContextMenu(for: game)
    }

    private var streamsSuffix: String {
        StreamCountLabel.visibleCount(for: game, matchStore: matchStore, sourcesStore: sourcesStore)
            .flatMap { StreamCountLabel.text(count: $0) }.map { ", \($0)" } ?? ""
    }

    private var footerText: String {
        if isUpdateDelayed { return "Update delayed" }
        return game.showsScore
            ? game.liveDetailText(at: presentationNow, abbreviated: true, isUpdateDelayed: false)
            : game.startTimeText
    }
}
