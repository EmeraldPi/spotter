import Playback
import SwiftUI

/// Sheet bindings for the coordinator's pending Multiview interactions. Dismissal is always an explicit,
/// ID-scoped coordinator command, so a stale sheet can never affect a newer request.
enum MultiviewPresentation {
    /// The full-session chooser. Exactly one presenter is active: the full-screen player when one exists,
    /// otherwise the root.
    @MainActor
    static func admission(coordinator: PlaybackCoordinator, presenter: Presenter) -> Binding<MultiviewAddition?> {
        let presentedID = coordinator.pendingAddition?.id
        return Binding(
            get: {
                switch presenter {
                case .player: coordinator.pendingAddition
                case .root: coordinator.singlePlayer == nil ? coordinator.pendingAddition : nil
                }
            },
            set: { newValue in
                guard newValue == nil, let presentedID else { return }
                coordinator.cancelAddition(id: presentedID)
            })
    }

    @MainActor
    static func swap(coordinator: PlaybackCoordinator) -> Binding<MultiviewPickerRoute?> {
        Binding(
            get: { coordinator.pendingSwapTileID.map(MultiviewPickerRoute.init) },
            set: { if $0 == nil { coordinator.clearSwapRequest() } })
    }

    enum Presenter { case root, player }
}
