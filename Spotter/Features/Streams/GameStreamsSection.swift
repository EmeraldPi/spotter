import SwiftUI
import Matching
import Playback
import SpotterModels

struct GameStreamsSection: View {
    let game: Game
    @Binding var chosen: MatchKind?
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

        VStack(spacing: 20) {
            if status == .ready, let matches {
                let kind = StreamKindSelection.displayed(chosen: chosen, matches: matches)
                let shortlist = StreamShortlist(matches.list(kind))
                let networks = NetworkResolver().networks(for: game)
                if let best = matches.best {
                    WatchButton(match: best) {
                        if let request = GamePlaybackEntry.watch(game: game, matches: matches) {
                            Task { await coordinator.play(request) }
                        }
                    }
                }
                StreamKindPicker(selection: Binding(get: { kind }, set: { chosen = $0 }), matches: matches)
                VStack(alignment: .leading, spacing: 16) {
                    if kind == .broadcast {
                        StreamListSection(
                            title: "National", matches: matches.national.filter(shortlist.visible.contains), gameID: game.id, networks: networks,
                            onPlay: { play($0, in: matches) }, onAddToMultiview: { add($0, in: matches) })
                        StreamListSection(
                            title: "Local", matches: matches.local.filter(shortlist.visible.contains), gameID: game.id, networks: networks,
                            onPlay: { play($0, in: matches) }, onAddToMultiview: { add($0, in: matches) })
                    } else {
                        StreamListSection(
                            title: nil, matches: shortlist.visible, gameID: game.id, networks: networks,
                            onPlay: { play($0, in: matches) }, onAddToMultiview: { add($0, in: matches) })
                    }
                    if !shortlist.others.isEmpty {
                        StreamOthersButton(shortlist: shortlist, isExpanded: $showsOthers)
                        if showsOthers {
                            StreamListSection(
                                title: nil, matches: shortlist.others, gameID: game.id, networks: networks,
                                onPlay: { play($0, in: matches) }, onAddToMultiview: { add($0, in: matches) })
                        }
                    }
                    if matches.list(kind).isEmpty {
                        Text(StreamKindSelection.emptyMessage(for: kind))
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    if !matches.tennisChannels.isEmpty {
                        StreamOthersButton(tennisChannels: matches.tennisChannels, isExpanded: $showsTennisChannels)
                        if showsTennisChannels {
                            StreamListSection(
                                title: nil, matches: matches.tennisChannels, gameID: game.id, networks: networks,
                                onPlay: { play($0, in: matches) }, onAddToMultiview: { add($0, in: matches) })
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                StreamsStatusView(status: status, game: game)
            }
        }
    }

    private func play(_ match: StreamMatch, in matches: GameMatches) {
        let request = GamePlaybackEntry.play(game: game, match: match, matches: matches)
        Task { await coordinator.play(request) }
    }

    private func add(_ match: StreamMatch, in matches: GameMatches) {
        let request = GamePlaybackEntry.add(game: game, match: match, matches: matches)
        Task { await coordinator.addToMultiview(request) }
    }
}
