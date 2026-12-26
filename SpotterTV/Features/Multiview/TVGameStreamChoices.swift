import Playback
import SpotterModels
import SwiftUI

/// One game's section in the TV swap picker: its fresh matches (Broadcast → Guide → Name), or, when they aged out, the
/// tile's own validated remaining queue. The coordinator still revalidates sources on selection.
struct TVGameStreamChoices: View {
    let game: Game
    let gameIndex: Int
    let fallbackRequest: PlaybackRequest?
    var occupied: Set<ChannelID> = []
    let onChoose: (PlaybackRequest) -> Void
    @Environment(MatchStore.self) private var matchStore

    var body: some View {
        let matches = matchStore.matches(for: game.id)
        Section {
            switch MultiviewPickerContent.content(matches: matches, fallback: fallbackRequest) {
            case .matches:
                if let matches {
                    let rows = [MatchKind.broadcast, .guide, .name].flatMap { kind in matches.list(kind).map { (kind, $0) } }
                    ForEach(Array(rows.enumerated()), id: \.offset) { rowIndex, row in
                        TVStreamChoiceRow(
                            channel: row.1.channel,
                            detail: "\(StreamKindSelection.title(for: row.0)) · \(row.1.sourceName)",
                            isUnavailable: occupied.contains(row.1.id),
                            identifier: "swap-choice.\(gameIndex).\(rowIndex)"
                        ) {
                            onChoose(.selected(game: game, match: row.1, matches: matches))
                        }
                    }
                }
            case .fallback:
                if let fallbackRequest {
                    ForEach(Array(fallbackRequest.queue.loadableRemainingCandidates.enumerated()), id: \.element.id) { rowIndex, candidate in
                        TVStreamChoiceRow(
                            channel: candidate.channel, detail: candidate.sourceName,
                            isUnavailable: occupied.contains(candidate.id),
                            identifier: "swap-choice.\(gameIndex).\(rowIndex)"
                        ) {
                            if let request = MultiviewPickerContent.fallbackRequest(fallbackRequest, selecting: candidate.id) {
                                onChoose(request)
                            }
                        }
                    }
                }
            case .empty:
                Text("No streams are available for this game right now.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
        } header: {
            Text(game.matchupTitle)
        }
    }
}
