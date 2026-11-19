import SwiftUI

struct GameDetailView: View {
    let gameID: String
    @Environment(ScheduleStore.self) private var scheduleStore

    var body: some View {
        let game = scheduleStore.game(id: gameID)
        let isLive = game?.isLive ?? false

        Group {
            if let game {
                ScrollView {
                    VStack(spacing: 24) {
                        GameHeaderView(game: game)
                        ContentUnavailableView("Streams coming soon", systemImage: "tv",
                            description: Text("Matching your IPTV channels to this game arrives in a later update."))
                    }
                    .padding()
                }
                .navigationTitle(game.shortName)
            } else {
                ContentUnavailableView("Game not found", systemImage: "sportscourt")
            }
        }
        .navigationBarTitleDisplayMode(.inline)
        .task(id: isLive) {
            do { try await Task.sleep(for: .milliseconds(300)) } catch { return }
            scheduleStore.setLiveContentVisible(isLive)
        }
        .onDisappear { scheduleStore.setLiveContentVisible(false) }
    }
}
