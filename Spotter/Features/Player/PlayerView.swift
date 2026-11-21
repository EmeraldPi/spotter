import Playback
import SwiftUI

/// The full-screen player: black aspect-fit video, status overlay and always-visible controls. Closing and
/// Add-to-Multiview are coordinator actions keyed by this controller's ID, so a stale view can never affect a newer
/// player; there is no blind `onDisappear` stop.
struct PlayerView: View {
    let controller: PlaybackController
    @Environment(PlaybackCoordinator.self) private var coordinator

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            PlaybackSurface(controller: controller)
                .ignoresSafeArea()
            PlayerStatusOverlay(controller: controller)
            PlayerControls(
                controller: controller,
                onClose: { coordinator.closeSingle(id: controller.id) },
                onAdd: {
                    let id = controller.id
                    let request = controller.request
                    Task { await coordinator.addToMultiview(request, fromSingleID: id) }
                })
        }
        .sheet(item: MultiviewPresentation.admission(coordinator: coordinator, presenter: .player)) { addition in
            MultiviewReplacementChooser(addition: addition).id(addition.id)
        }
        .preferredColorScheme(.dark)
        .statusBarHidden()
    }
}
