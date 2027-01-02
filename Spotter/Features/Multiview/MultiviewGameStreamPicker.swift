import Playback
import SpotterModels
import SwiftUI

/// One game's section in the swap picker: its fresh matches (confirmed streams first, the rest behind one row), or, when they aged out,
/// the tile's own validated remaining queue. The coordinator still revalidates sources on selection.
struct MultiviewGameStreamPicker: View {
    let game: Game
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
                    ForEach(shortlist.visible) { row(for: $0, in: matches) }
                    if !shortlist.others.isEmpty {
                        StreamOthersButton(shortlist: shortlist, isExpanded: $showsOthers)
                        if showsOthers {
                            ForEach(shortlist.others) { row(for: $0, in: matches) }
                        }
                    }
                    if !matches.tennisChannels.isEmpty {
                        StreamOthersButton(tennisChannels: matches.tennisChannels, isExpanded: $showsTennisChannels)
                        if showsTennisChannels {
                            ForEach(matches.tennisChannels) { row(for: $0, in: matches) }
                        }
                    }
                }
            case .fallback:
                if let fallbackRequest {
                    ForEach(fallbackRequest.queue.loadableRemainingCandidates) { candidate in
                        MultiviewStreamRow(
                            channel: candidate.channel, detail: candidate.sourceName,
                            isUnavailable: occupied.contains(candidate.id)
                        ) {
                            if let request = MultiviewPickerContent.fallbackRequest(
                                fallbackRequest, selecting: candidate.id)
                            {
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

    private func row(for match: StreamMatch, in matches: GameMatches) -> MultiviewStreamRow {
        MultiviewStreamRow(
            channel: match.channel, detail: "\(StreamKindSelection.title(for: match.kind)) · \(match.sourceName)",
            isUnavailable: occupied.contains(match.id)
        ) {
            onChoose(.selected(game: game, match: match, matches: matches))
        }
    }
}
