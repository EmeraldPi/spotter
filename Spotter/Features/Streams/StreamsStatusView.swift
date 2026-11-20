import SwiftUI
import SpotterModels

enum StreamsStatus: Equatable {
    case noSources, pending, noStreams, ready

    /// Priority: no sources, then streams to show (even while a rematch runs), then pending, then none found.
    static func resolve(hasSources: Bool, isPending: Bool, matches: GameMatches?) -> StreamsStatus {
        if !hasSources { return .noSources }
        if (matches?.streamCount ?? 0) > 0 { return .ready }
        return isPending ? .pending : .noStreams
    }
}

struct StreamsStatusView: View {
    let status: StreamsStatus
    let game: Game
    @Environment(\.openSearch) private var openSearch

    var body: some View {
        switch status {
        case .noSources:
            SourcesBanner()
        case .pending:
            ProgressView("Finding streams…")
                .frame(maxWidth: .infinity)
                .padding(.vertical, 24)
        case .noStreams:
            ContentUnavailableView {
                Label("No streams found", systemImage: "tv.slash")
            } description: {
                Text("None of your channels seem to show this game.")
            } actions: {
                Button("Search Channels") {
                    openSearch("\(game.away.shortName) \(game.home.shortName)")
                }
            }
        case .ready:
            EmptyView()
        }
    }
}
