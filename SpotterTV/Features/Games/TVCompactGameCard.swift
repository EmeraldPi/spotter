import SwiftUI
import SpotterModels

struct TVCompactGameCard: View {
    let game: Game
    static let width: CGFloat = 400

    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(MatchStore.self) private var matchStore
    @Environment(SourcesStore.self) private var sourcesStore

    var body: some View {
        NavigationLink(value: GameRoute.game(id: game.id)) {
            VStack(alignment: .leading, spacing: 8) {
                CompactTeamLine(competitor: game.away, showsScore: game.showsScore)
                CompactTeamLine(competitor: game.home, showsScore: game.showsScore)
                HStack {
                    Text(footerText)
                        .foregroundStyle(game.isLive ? AnyShapeStyle(.red) : AnyShapeStyle(.secondary))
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
        .accessibilityLabel(game.accessibilitySummary + streamsSuffix)
        .accessibilityIdentifier("card.\(game.id)")
        .gameContextMenu(for: game)
    }

    private var streamsSuffix: String {
        StreamCountLabel.visibleCount(for: game, matchStore: matchStore, sourcesStore: sourcesStore)
            .flatMap { StreamCountLabel.text(count: $0) }.map { ", \($0)" } ?? ""
    }

    private var footerText: String {
        game.showsScore ? game.liveDetailText(abbreviated: true) : game.startTimeText
    }
}
