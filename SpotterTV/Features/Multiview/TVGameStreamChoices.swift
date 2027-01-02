import Playback
import SpotterModels
import SwiftUI

/// One game's section in the TV swap picker: its fresh matches (confirmed streams first, the rest behind one row), or, when they aged out, the
/// tile's own validated remaining queue. The coordinator still revalidates sources on selection.
struct TVGameStreamChoices: View {
    let game: Game
    let gameIndex: Int
    let fallbackRequest: PlaybackRequest?
    var occupied: Set<ChannelID> = []
    let onChoose: (PlaybackRequest) -> Void
    @State private var showsOthers = false
    @State private var showsTennisChannels = false
    @Environment(MatchStore.self) private var matchStore

    var body: some View {
        let matches = matchStore.matches(for: game.id)
        Section {
            switch MultiviewPickerContent.content(matches: matches, fallback: fallbackRequest) {
            case .matches:
                if let matches {
                    let shortlist = StreamShortlist(MultiviewPickerContent.choices(matches))
                    ForEach(Array(shortlist.visible.enumerated()), id: \.element.id) { rowIndex, match in
                        row(for: match, at: rowIndex, in: matches)
                    }
                    if !shortlist.others.isEmpty {
                        StreamOthersButton(shortlist: shortlist, isExpanded: $showsOthers)
                        if showsOthers {
                            ForEach(Array(shortlist.others.enumerated()), id: \.element.id) { rowIndex, match in
                                row(for: match, at: shortlist.visible.count + rowIndex, in: matches)
                            }
                        }
                    }
                    if !matches.tennisChannels.isEmpty {
                        StreamOthersButton(tennisChannels: matches.tennisChannels, isExpanded: $showsTennisChannels)
                        if showsTennisChannels {
                            let offset = shortlist.visible.count + shortlist.others.count
                            ForEach(Array(matches.tennisChannels.enumerated()), id: \.element.id) { rowIndex, match in
                                row(for: match, at: offset + rowIndex, in: matches)
                            }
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

    private func row(for match: StreamMatch, at index: Int, in matches: GameMatches) -> TVStreamChoiceRow {
        TVStreamChoiceRow(
            channel: match.channel, detail: "\(StreamKindSelection.title(for: match.kind)) · \(match.sourceName)",
            isUnavailable: occupied.contains(match.id), identifier: "swap-choice.\(gameIndex).\(index)"
        ) {
            onChoose(.selected(game: game, match: match, matches: matches))
        }
    }
}
