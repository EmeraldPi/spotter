import SwiftUI
import SpotterModels

struct StreamsStatusView: View {
    let status: StreamsStatus
    let game: Game
    @Environment(\.openSearch) private var openSearch

    var body: some View {
        switch status {
        case .noSources:
            SourcesBanner()
        case .noEnabledSources:
            SourcesBanner(text: "Turn on an IPTV source to find streams")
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
                    Button("Search Channels") {
                        openSearch(query)
                    }
                }
            }
        case .ready:
            EmptyView()
        }
    }
}
