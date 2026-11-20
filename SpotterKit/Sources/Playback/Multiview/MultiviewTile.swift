import Foundation
import Observation
import SpotterModels

/// One stable assignment in a multiview session. The ID survives Swap and role changes; the controller is
/// replaced only by `MultiviewSession.replace`. Game metadata is a retained, memory-only snapshot.
@MainActor @Observable
public final class MultiviewTile: Identifiable {
    public let id: UUID
    public internal(set) var controller: PlaybackController
    public internal(set) var game: Game?

    init(controller: PlaybackController, game: Game?) {
        self.id = UUID()
        self.controller = controller
        self.game = game
    }
}
