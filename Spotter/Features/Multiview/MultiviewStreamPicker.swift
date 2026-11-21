import Playback
import SpotterModels
import SwiftUI

/// "Swap stream": pick another match for one tile, from its own game first, then other matched games.
struct MultiviewStreamPicker: View {
    let tileID: UUID
    @Environment(PlaybackCoordinator.self) private var coordinator
    @Environment(ScheduleStore.self) private var scheduleStore
    @Environment(MatchStore.self) private var matchStore
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let session = coordinator.multiview
        let tile = session.tile(id: tileID)
        let occupied = MultiviewPickerContent.occupiedChannels(
            session.tiles.map { (id: $0.id, channel: $0.controller.currentCandidate.channel.id) }, excluding: tileID)
        let current = tile?.game.flatMap {
            MultiviewPickerContent.currentGame(gameID: $0.id, schedule: scheduleStore.games, retained: $0)
        }
        let others = MultiviewPickerContent.otherGames(
            schedule: scheduleStore.games, excluding: current?.id, matches: { matchStore.matches(for: $0) })
        NavigationStack {
            List {
                if let tile, let current {
                    MultiviewGameStreamPicker(
                        game: current, fallbackRequest: tile.controller.request, occupied: occupied, onChoose: choose)
                }
                ForEach(others) { game in
                    MultiviewGameStreamPicker(game: game, fallbackRequest: nil, occupied: occupied, onChoose: choose)
                }
            }
            .overlay {
                if current == nil && others.isEmpty {
                    ContentUnavailableView(
                        "No Other Streams", systemImage: "tv.slash",
                        description: Text("No matched games have streams to swap in right now."))
                }
            }
            .navigationTitle("Swap Stream")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            }
            .onChange(of: tile == nil) { _, gone in if gone { dismiss() } }
        }
    }

    private func choose(_ request: PlaybackRequest) {
        let id = tileID
        dismiss()
        Task { _ = await coordinator.replace(tileID: id, with: request) }
    }
}
