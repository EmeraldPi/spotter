import SwiftUI
import Matching
import Playback
import SpotterModels

/// The game page's streams: Watch, click-to-select kinds, and the rows. Same status resolution and play/add routing as
/// the phone's section; every row closure captures THAT row's match.
struct TVGameStreamsSection: View {
    let game: Game
    @Binding var chosen: MatchKind?
    var watchFocus: FocusState<Bool>.Binding
    @State private var showsOthers = false
    @State private var showsTennisChannels = false
    @Environment(MatchStore.self) private var matchStore
    @Environment(SourcesStore.self) private var sourcesStore
    @Environment(PlaybackCoordinator.self) private var coordinator

    var body: some View {
        let matches = matchStore.matches(for: game.id)
        let status = StreamsStatus.resolve(
            hasSources: sourcesStore.hasSources,
            hasEnabledSources: sourcesStore.hasEnabledSources,
            isPending: matchStore.isPending(gameID: game.id, currentContentRevision: sourcesStore.contentRevision),
            matches: matches)

        VStack(alignment: .leading, spacing: 32) {
            if status == .ready, let matches {
                let displayed = StreamKindSelection.displayed(chosen: chosen, matches: matches)
                let shortlist = StreamShortlist(matches.list(displayed))
                let national = matches.national.filter(shortlist.visible.contains)
                let networks = NetworkResolver().networks(for: game)
                if let best = matches.best {
                    WatchButton(match: best) {
                        if let request = GamePlaybackEntry.watch(game: game, matches: matches) {
                            Task { await coordinator.play(request) }
                        }
                    }
                    .focused(watchFocus)
                    .focusSection()
                }
                TVChoiceButtons(
                    title: "Stream type", options: MatchKind.allCases,
                    label: { "\(StreamKindSelection.title(for: $0)) · \(matches.list($0).count)" },
                    selection: Binding(get: { displayed }, set: { chosen = $0 }))
                VStack(alignment: .leading, spacing: 20) {
                    if displayed == .broadcast {
                        TVStreamRowsSection(
                            title: "National", rows: national, offset: 0, game: game, matches: matches, networks: networks)
                        TVStreamRowsSection(
                            title: "Local", rows: matches.local.filter(shortlist.visible.contains), offset: national.count, game: game,
                            matches: matches, networks: networks)
                    } else {
                        TVStreamRowsSection(
                            title: nil, rows: shortlist.visible, offset: 0, game: game, matches: matches, networks: networks)
                    }
                    if !shortlist.others.isEmpty {
                        StreamOthersButton(shortlist: shortlist, isExpanded: $showsOthers)
                        if showsOthers {
                            TVStreamRowsSection(
                                title: nil, rows: shortlist.others, offset: shortlist.visible.count, game: game,
                                matches: matches, networks: networks)
                        }
                    }
                    if matches.list(displayed).isEmpty {
                        Text(StreamKindSelection.emptyMessage(for: displayed))
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    if !matches.tennisChannels.isEmpty {
                        StreamOthersButton(tennisChannels: matches.tennisChannels, isExpanded: $showsTennisChannels)
                        if showsTennisChannels {
                            TVStreamRowsSection(
                                title: nil, rows: matches.tennisChannels, offset: matches.list(displayed).count, game: game,
                                matches: matches, networks: networks)
                        }
                    }
                }
            } else {
                TVStreamsStatusView(status: status, game: game)
            }
        }
    }
}
