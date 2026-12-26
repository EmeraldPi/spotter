import SwiftUI
import SpotterModels

struct GameDetailView: View {
    let gameID: String
    @Environment(ScheduleStore.self) private var scheduleStore
    @State private var chosen: MatchKind? = InitialStreamKindArgument.value
    @Environment(\.openTab) private var openTab

    var body: some View {
        TimelineView(.everyMinute) { context in
            content(now: scheduleStore.feedNow(context.date))
        }
    }

    @ViewBuilder
    private func content(now: Date) -> some View {
        let game = scheduleStore.game(id: gameID)
        let needsPolling = game.map { ScheduleStore.needsPolling(in: [$0], now: now) } ?? false

        Group {
            if let game {
                ScrollView {
                    VStack(spacing: 20) {
                        GameHeaderView(game: game)
                        GameStreamsSection(game: game, chosen: $chosen)
                    }
                    .padding()
                }
                .navigationTitle(game.matchupShortTitle)
                .toolbar {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button("Multiview", systemImage: "rectangle.split.2x2") { openTab(.multiview) }
                    }
                }
            } else {
                ContentUnavailableView("Game not found", systemImage: "sportscourt")
            }
        }
        .navigationBarTitleDisplayMode(.inline)
        .liveScoreLease(needsPolling: needsPolling)
    }
}

#if DEBUG
#Preview("Game page – matches") {
    GamePagePreview(game: PreviewData.liveGame, matchStore: PreviewData.matchStore(), sourcesStore: PreviewData.demoSourcesStore())
}

#Preview("Game page – only guide") {
    let full = PreviewData.matchResults[PreviewData.liveGame.id] ?? .empty(gameID: PreviewData.liveGame.id)
    let guideOnly = GameMatches(gameID: full.gameID, national: [], local: [], guide: full.guide, name: [])
    GamePagePreview(
        game: PreviewData.liveGame, matchStore: PreviewData.matchStore(results: [full.gameID: guideOnly]),
        sourcesStore: PreviewData.demoSourcesStore())
}

#Preview("Game page – no streams") {
    GamePagePreview(game: PreviewData.noMatchGame, matchStore: PreviewData.matchStore(), sourcesStore: PreviewData.demoSourcesStore())
}

#Preview("Game page – no sources") {
    GamePagePreview(game: PreviewData.liveGame, matchStore: PreviewData.matchStore(results: [:]), sourcesStore: PreviewData.sourcesStore())
}

#Preview("Game page – finding streams") {
    GamePagePreview(game: PreviewData.liveGame, matchStore: PreviewData.matchStore(results: [:]), sourcesStore: PreviewData.demoSourcesStore())
}
#endif
