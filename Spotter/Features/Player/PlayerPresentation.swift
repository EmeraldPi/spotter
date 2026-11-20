import Playback
import SwiftUI

/// Bridges the coordinator's single player to `fullScreenCover(item:)`. The binding captures the presented
/// controller's ID when it is built, so a dismissal that was already in flight for A can never close B.
enum PlayerPresentation {
    @MainActor
    static func binding(coordinator: PlaybackCoordinator) -> Binding<PlaybackController?> {
        let presentedID = coordinator.singlePlayer?.id
        return Binding(
            get: { coordinator.singlePlayer },
            set: { newValue in
                guard newValue == nil, let presentedID else { return }
                coordinator.closeSingle(id: presentedID)  // no-op unless that controller is still presented
            })
    }
}
