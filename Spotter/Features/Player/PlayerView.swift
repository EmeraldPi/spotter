import Playback
import SwiftUI

/// The full-screen player: black aspect-fit video, status overlay (always visible) and controls that fade after 4 s; a tap on the video toggles them. Closing and
/// Add-to-Multiview are coordinator actions keyed by this controller's ID, so a stale view can never affect a newer
/// player; there is no blind `onDisappear` stop.
struct PlayerView: View {
    let controller: PlaybackController
    @Environment(PlaybackCoordinator.self) private var coordinator
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOverEnabled
    private let orientationLock = PlayerOrientationLock.shared
    @State private var chrome = AutoHidingVisibility()
    /// Built on appear, once the coordinator is in the environment.
    @State private var pip: PlayerPiPController?
    /// The window scene this player is in (reported once the view has a window).
    @State private var sceneID: String?

    var body: some View {
        // VoiceOver users cannot tap the video to reveal controls, so they stay visible then.
        let showsControls = chrome.isVisible || voiceOverEnabled
        ZStack {
            // The one chrome-toggle target: a dedicated layer behind everything. The video surface and the layers
            // above never carry the toggle, so taps on controls or status content cannot reach it.
            Color.black
                .ignoresSafeArea()
                .contentShape(.rect)
                .onTapGesture { chrome.toggle() }
            PlaybackSurface(controller: controller)
                .ignoresSafeArea()
                .allowsHitTesting(false)
            PlayerSubtitleOverlay(controller: controller)
            // Status content swallows its own taps (they do nothing); transparent space around it still reaches the video.
            PlayerStatusOverlay(controller: controller)
                .contentShape(.rect)
                .onTapGesture {}
            PlayerControls(
                controller: controller,
                onClose: { coordinator.closeSingle(id: controller.id) },
                onAdd: {
                    let id = controller.id
                    let request = controller.request
                    Task { await coordinator.addToMultiview(request, fromSingleID: id) }
                },
                onInteract: { chrome.interact() },
                pip: pip,
                // Hidden rows take no touches (the first tap reaches the video and only reveals them); the AirPlay
                // notice between them stays up whatever the chrome is doing.
                isShown: showsControls,
                sceneID: sceneID
            )
            .animation(reduceMotion ? nil : .smooth, value: showsControls)
        }
        .background { SceneCaptureProbe { controller.setScreenMirrored($0) } }
        .background {
            PlayerSceneProbe {
                // Keep the last attached scene through a detach: the dismissal restores that scene.
                guard let id = $0 else { return }
                sceneID = id
                orientationLock.refresh(scene: id)
            }
        }
        .onGeometryChange(for: Bool.self) { $0.size.width > $0.size.height } action: { _ in
            orientationLock.refresh(scene: sceneID)
        }
        .onAppear {
            orientationLock.refresh(scene: sceneID)
            chrome.interact()
            let binding = pip ?? PlayerPiPController(
                controller: controller, coordinator: coordinator,
                makeSystem: { AVPictureInPictureSystemController(source: $0) })
            pip = binding
            binding.sync()
        }
        .onChange(of: controller.pictureSourceRevision) { pip?.sync() }
        .onDisappear {
            orientationLock.playerEnded(id: controller.id, scene: sceneID)
            chrome.cancel()
            pip?.stop()
        }
        .sheet(item: MultiviewPresentation.admission(coordinator: coordinator, presenter: .player)) { addition in
            MultiviewReplacementChooser(addition: addition).id(addition.id)
        }
        .preferredColorScheme(.dark)
        .statusBarHidden()
    }
}
