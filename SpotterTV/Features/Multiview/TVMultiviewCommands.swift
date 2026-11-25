import Foundation
import Observation
import Playback

/// What the TV Multiview screen does with the remote. Focus only highlights a tile; a click is the one action that moves
/// audio (owner decision, click-to-select). Audio moves by volume only, so the stable primary and every engine stay put.
@MainActor @Observable final class TVMultiviewCommands {
    private(set) var highlightedTileID: UUID?

    /// Focus moved: highlight only. Never calls the coordinator.
    func focusChanged(to tileID: UUID?) {
        guard highlightedTileID != tileID else { return }  // @Observable notifies on equal writes
        highlightedTileID = tileID
    }

    /// Click: moves audio to the tile. The coordinator ignores the audible tile and any non-foreground or non-Multiview context.
    func click(tileID: UUID, coordinator: PlaybackCoordinator) async {
        await coordinator.selectAudio(tileID: tileID)
    }

    func perform(_ item: TVTileMenuItem, tileID: UUID, coordinator: PlaybackCoordinator) async {
        switch item {
        case .retry: await coordinator.retry(tileID: tileID)
        case .tryNextStream: await coordinator.tryNext(tileID: tileID)
        case .swapStream: coordinator.requestSwap(tileID: tileID)
        case .remove: coordinator.removeTile(tileID: tileID)
        }
    }

    /// Drops a highlight whose tile left the session (remove, Stop All, swap).
    func reconcile(tileIDs: [UUID]) {
        guard let id = highlightedTileID, !tileIDs.contains(id) else { return }
        highlightedTileID = nil
    }
}
