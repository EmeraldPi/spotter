import SwiftUI
import SpotterModels

/// The non-ready states of a game's streams: no sources, none enabled, still matching, or nothing found.
struct TVStreamsStatusView: View {
    let status: StreamsStatus
    let game: Game
    @Environment(\.openSearch) private var openSearch

    var body: some View {
        switch status {
        case .noSources:
            TVSourcesBanner()
        case .noEnabledSources:
            TVSourcesBanner(text: "Turn on an IPTV source to find streams")
        case .pending:
            ProgressView("Finding streams…")
                .frame(maxWidth: .infinity)
                .padding(.vertical, 24)
        case .noStreams:
            let query = SearchPrefill.query(for: game)
            ContentUnavailableView {
                Label("No streams found", systemImage: "tv.slash")
            } description: {
                Text("None of your channels seem to show this game.")
            } actions: {
                if !query.isEmpty {
                    Button("Search Channels") { openSearch(query) }
                }
            }
            .frame(maxWidth: .infinity)
            .focusSection()
        case .ready:
            EmptyView()
        }
    }
}
