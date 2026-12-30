import SwiftUI
import Playback
import SpotterModels

/// One titled list of stream rows. Rows are indexed across the whole displayed list (National before Local under
/// Broadcast), and each row's closures capture that row's own match.
struct TVStreamRowsSection: View {
    let title: String?
    let rows: [StreamMatch]
    let offset: Int
    let game: Game
    let matches: GameMatches
    let networks: [NetworkRef]
    @Environment(PlaybackCoordinator.self) private var coordinator

    var body: some View {
        if !rows.isEmpty {
            LazyVStack(alignment: .leading, spacing: 12) {
                if let title {
                    Text(title)
                        .font(.title3.bold())
                        .accessibilityAddTraits(.isHeader)
                }
                ForEach(Array(rows.enumerated()), id: \.element.id) { position, match in
                    TVStreamRow(
                        match: match, gameID: game.id, networks: networks, index: offset + position,
                        onPlay: { play(match) }, onAddToMultiview: { add(match) })
                }
            }
        }
    }

    private func play(_ match: StreamMatch) {
        let request = GamePlaybackEntry.play(game: game, match: match, matches: matches)
        Task { await coordinator.play(request) }
    }

    private func add(_ match: StreamMatch) {
        let request = GamePlaybackEntry.add(game: game, match: match, matches: matches)
        Task { await coordinator.addToMultiview(request) }
    }
}
