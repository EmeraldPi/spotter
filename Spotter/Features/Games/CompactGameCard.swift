import SwiftUI
import SpotterModels

struct CompactGameCard: View {
    let game: Game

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
            .padding(12)
            .background(.fill.tertiary, in: .rect(cornerRadius: 16))
            .contentShape(.rect(cornerRadius: 16))
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(game.accessibilitySummary + streamsSuffix)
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
