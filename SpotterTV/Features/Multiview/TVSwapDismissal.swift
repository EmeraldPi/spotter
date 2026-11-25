import Foundation
import Playback
import SwiftUI

/// The swap picker's presentation binding on TV. It never uses the phone binding (the shared swap presenter), whose nil setter calls
/// `clearSwapRequest()` unconditionally: a stale Menu dismissal of picker A that arrives after picker B opened would then
/// clear B. Here the presented tile ID is captured when the binding is evaluated and a dismissal clears the request only if
/// it is still that tile's (review 5). The view itself never clears on disappear.
enum TVSwapDismissal {
    /// True iff the dismissed picker is the one still pending.
    static func shouldClear(pending: UUID?, dismissedTileID: UUID) -> Bool {
        pending == dismissedTileID
    }

    @MainActor
    static func binding(coordinator: PlaybackCoordinator) -> Binding<MultiviewPickerRoute?> {
        let presentedID = coordinator.pendingSwapTileID
        return Binding(
            get: { coordinator.pendingSwapTileID.map(MultiviewPickerRoute.init) },
            set: { newValue in
                guard newValue == nil, let presentedID else { return }
                if shouldClear(pending: coordinator.pendingSwapTileID, dismissedTileID: presentedID) {
                    coordinator.clearSwapRequest()
                }
            })
    }
}
