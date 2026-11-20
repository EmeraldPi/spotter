import SwiftUI
import Matching
import SpotterModels

struct GameStreamsSection: View {
    let game: Game
    @Binding var chosen: MatchKind?
    @Binding var alert: ComingSoonAlert?
    @Environment(MatchStore.self) private var matchStore
    @Environment(SourcesStore.self) private var sourcesStore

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
                let networks = NetworkResolver().networks(for: game)
                if let best = matches.best {
                    WatchButton(match: best) { alert = .playback(best.channel.name) }
                }
                StreamKindPicker(selection: Binding(get: { kind }, set: { chosen = $0 }), matches: matches)
                VStack(alignment: .leading, spacing: 16) {
                    if kind == .broadcast {
                        StreamListSection(
                            title: "National", matches: matches.national, gameID: game.id, networks: networks,
                            onPlay: { alert = .playback($0.channel.name) }, onAddToMultiview: { alert = .multiview })
                        StreamListSection(
                            title: "Local", matches: matches.local, gameID: game.id, networks: networks,
                            onPlay: { alert = .playback($0.channel.name) }, onAddToMultiview: { alert = .multiview })
                    } else {
                        StreamListSection(
                            title: nil, matches: matches.list(kind), gameID: game.id, networks: networks,
                            onPlay: { alert = .playback($0.channel.name) }, onAddToMultiview: { alert = .multiview })
                    }
                    if matches.list(kind).isEmpty {
                        Text(StreamKindSelection.emptyMessage(for: kind))
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                StreamsStatusView(status: status, game: game)
            }
        }
    }
}
