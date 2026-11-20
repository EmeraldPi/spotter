import SwiftUI
import SpotterModels

#if DEBUG
struct GamePagePreview: View {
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
        .environment(PlaybackCoordinator.preview())
        .preferredColorScheme(.dark)
    }
}
#endif
