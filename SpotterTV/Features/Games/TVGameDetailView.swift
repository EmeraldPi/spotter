import SwiftUI
import SpotterModels

struct TVGameDetailView: View {
    let gameID: String
    @Environment(ScheduleStore.self) private var scheduleStore

    var body: some View {
        let game = scheduleStore.game(id: gameID)
        let isLive = game?.isLive ?? false

        Group {
            if let game {
                ScrollView {
                    TVGameHeaderView(game: game)
                        .padding(.horizontal, 80)
                        .padding(.vertical, 40)
                }
                .navigationTitle(game.shortName)
            } else {
                ContentUnavailableView("Game not found", systemImage: "sportscourt")
            }
        }
        .liveScoreLease(hasLive: isLive)
    }
}
