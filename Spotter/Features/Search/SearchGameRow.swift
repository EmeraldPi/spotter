import SwiftUI
import SpotterModels

struct SearchGameRow: View {
    let game: Game

    var body: some View {
        NavigationLink(value: SearchRoute(gameID: game.id)) {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(game.matchupTitle).font(.body).lineLimit(2)
                    Text(game.league.name).font(.subheadline).foregroundStyle(.secondary)
                }
                Spacer(minLength: 8)
                VStack(alignment: .trailing, spacing: 4) {
                    if game.isLive { LiveBadge(text: game.status.shortDetail) }
                    GameScoreOrTimeView(
                        game: game, scoreFont: .subheadline, timeFont: .subheadline,
                        startFormat: .dateTime.weekday(.abbreviated).hour().minute())
                }
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(game.league.name), \(game.accessibilitySummary)")
    }
}
