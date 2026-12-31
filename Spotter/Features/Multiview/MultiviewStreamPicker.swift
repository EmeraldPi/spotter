import Playback
import SpotterModels
import SwiftUI

/// Picks a stream for Multiview: a replacement for one tile (its own game first), or a new tile when `tileID` is nil.
/// Other matched games are one row each that opens that game's streams.
struct MultiviewStreamPicker: View {
    let tileID: UUID?
    @Environment(PlaybackCoordinator.self) private var coordinator
    @Environment(ScheduleStore.self) private var scheduleStore
    @Environment(MatchStore.self) private var matchStore
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let session = coordinator.multiview
        let tile = tileID.flatMap { session.tile(id: $0) }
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
                if !others.isEmpty {
                    Section(tileID == nil ? "Games" : "Other Games") {
                        ForEach(others) { game in
                            NavigationLink(value: game) {
                                LabeledContent(game.matchupTitle) {
                                    Text("\(matchStore.matches(for: game.id)?.streamCount ?? 0) streams")
                                }
                            }
                        }
                    }
                }
            }
            .overlay {
                if current == nil && others.isEmpty {
                    ContentUnavailableView(
                        tileID == nil ? "No Streams" : "No Other Streams", systemImage: "tv.slash",
                        description: Text("No matched games have streams right now."))
                }
            }
            .navigationTitle(tileID == nil ? "Add Stream" : "Replace Stream")
            .navigationBarTitleDisplayMode(.inline)
            .navigationDestination(for: Game.self) { game in
                List {
                    MultiviewGameStreamPicker(game: game, fallbackRequest: nil, occupied: occupied, onChoose: choose)
                }
                .navigationTitle(game.matchupShortTitle)
                .navigationBarTitleDisplayMode(.inline)
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            }
            .onChange(of: tile == nil) { _, gone in if gone { dismiss() } }
        }
    }

    private func choose(_ request: PlaybackRequest) {
        let id = tileID
        dismiss()
        Task {
            if let id {
                _ = await coordinator.replace(tileID: id, with: request)
            } else {
                await coordinator.addToMultiview(request)
            }
        }
    }
}
