import Playback
import SpotterModels
import SwiftUI

/// "Swap Stream" on TV: pick another match for one tile, from its own game first, then other matched games. Cancel is the
/// last list row (so it is reachable by construction, also with no alternatives), and the empty message is a row, never an
/// overlay that could cover it. Every dismissal (Cancel, choosing, Menu) goes through `TVSwapDismissal.binding`, which
/// is scoped to the presented tile.
struct TVStreamPicker: View {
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
        let offset = current == nil ? 0 : 1
        NavigationStack {
            List {
                if let tile, let current {
                    TVGameStreamChoices(
                        game: current, gameIndex: 0, fallbackRequest: tile.controller.request, occupied: occupied, onChoose: choose)
                }
                ForEach(Array(others.enumerated()), id: \.element.id) { index, game in
                    TVGameStreamChoices(game: game, gameIndex: index + offset, fallbackRequest: nil, occupied: occupied, onChoose: choose)
                }
                if current == nil && others.isEmpty {
                    ContentUnavailableView(
                        "No Other Streams", systemImage: "tv.slash",
                        description: Text("No matched games have streams to swap in right now."))
                }
                Section {
                    Button("Cancel") { dismiss() }
                        .accessibilityIdentifier("swap-cancel")
                }
            }
            .navigationTitle("Swap Stream")
            .onChange(of: tile == nil) { _, gone in if gone { dismiss() } }
        }
    }

    private func choose(_ request: PlaybackRequest) {
        let id = tileID
        dismiss()
        Task { _ = await coordinator.replace(tileID: id, with: request) }
    }
}
