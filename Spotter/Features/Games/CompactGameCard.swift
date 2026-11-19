import SwiftUI
import SpotterModels

struct CompactGameCard: View {
    let game: Game

    var body: some View {
        NavigationLink(value: GameRoute.game(id: game.id)) {
            VStack(alignment: .leading, spacing: 8) {
                CompactTeamLine(competitor: game.away, showsScore: game.showsScore)
                CompactTeamLine(competitor: game.home, showsScore: game.showsScore)
                HStack {
                    Text(footerText)
                        .foregroundStyle(game.isLive ? AnyShapeStyle(.red) : AnyShapeStyle(.secondary))
                    Spacer(minLength: 4)
                    if let broadcast = game.primaryBroadcastName {
                        Text(broadcast).foregroundStyle(.secondary)
                    }
                }
                .font(.caption)
                .lineLimit(1)
            }
            .padding(12)
            .background(.fill.tertiary, in: .rect(cornerRadius: 16))
            .contentShape(.rect(cornerRadius: 16))
        }
        .buttonStyle(.plain)
        .gameContextMenu(for: game)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(game.accessibilitySummary)
    }

    private var footerText: String {
        game.showsScore ? game.status.shortDetail : game.startTimeText
    }
}
