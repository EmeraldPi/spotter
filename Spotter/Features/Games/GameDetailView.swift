import SwiftUI
import SpotterModels

struct GameDetailView: View {
    let gameID: String
    @Environment(ScheduleStore.self) private var scheduleStore
    @State private var chosen: MatchKind? = InitialStreamKindArgument.value
    @State private var alert: ComingSoonAlert?

    var body: some View {
        let game = scheduleStore.game(id: gameID)
        let isLive = game?.isLive ?? false

        Group {
            if let game {
                ScrollView {
                    VStack(spacing: 20) {
                        GameHeaderView(game: game)
                        GameStreamsSection(game: game, chosen: $chosen, alert: $alert)
                    }
                    .padding()
                }
                .navigationTitle(game.shortName)
                .toolbar {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button("Multiview", systemImage: "rectangle.split.2x2") { alert = .multiview }
                    }
                }
            } else {
                ContentUnavailableView("Game not found", systemImage: "sportscourt")
            }
        }
        .navigationBarTitleDisplayMode(.inline)
        .comingSoonAlert($alert)
        .task(id: isLive) {
            do { try await Task.sleep(for: .milliseconds(300)) } catch { return }
            scheduleStore.setLiveContentVisible(isLive)
        }
        .onDisappear { scheduleStore.setLiveContentVisible(false) }
    }
}

#if DEBUG
private struct GamePagePreview: View {
    let game: Game
    let matchStore: MatchStore
    let sourcesStore: SourcesStore

    var body: some View {
        NavigationStack {
            GameDetailView(gameID: game.id)
        }
        .environment(PreviewData.scheduleStore())
        .environment(matchStore)
        .environment(sourcesStore)
        .preferredColorScheme(.dark)
    }
}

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
