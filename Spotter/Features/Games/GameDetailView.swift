import SwiftUI
import SpotterModels

struct GameDetailView: View {
    let gameID: String
    @Environment(ScheduleStore.self) private var scheduleStore
    @State private var leaseOwner = UUID()
    @State private var chosen: MatchKind? = InitialStreamKindArgument.value
    @Environment(\.openTab) private var openTab

    var body: some View {
        let game = scheduleStore.game(id: gameID)
        let isLive = game?.isLive ?? false

        Group {
            if let game {
                ScrollView {
                    VStack(spacing: 20) {
                        GameHeaderView(game: game)
                        GameStreamsSection(game: game, chosen: $chosen)
                    }
                    .padding()
                }
                .navigationTitle(game.shortName)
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
        // Each screen holds its own lease, so another screen appearing or disappearing cannot cancel it.
        .onAppear { scheduleStore.setLiveContentVisible(isLive, owner: leaseOwner) }
        .onChange(of: isLive) { _, live in scheduleStore.setLiveContentVisible(live, owner: leaseOwner) }
        .onDisappear { scheduleStore.setLiveContentVisible(false, owner: leaseOwner) }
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
