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
    @State private var chrome = AutoHidingVisibility()
    /// Built on appear, once the coordinator is in the environment.
    @State private var pip: PlayerPiPController?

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
                pip: pip
            )
            .opacity(showsControls ? 1 : 0)
            // Hidden controls take no touches: the first tap reaches the video and only reveals them.
            .allowsHitTesting(showsControls)
            .accessibilityHidden(!showsControls)
            // Above the bottom row, whatever the chrome is doing.
            VStack {
                Spacer()
                PlayerAirPlayNotice(controller: controller)
                    .padding(.bottom, 88)
            }
        }
        .background { SceneCaptureProbe { controller.setScreenMirrored($0) } }
        .animation(reduceMotion ? nil : .smooth, value: showsControls)
        .onAppear {
            chrome.interact()
            let binding = pip ?? PlayerPiPController(
                controller: controller, coordinator: coordinator,
                makeSystem: { AVPictureInPictureSystemController(source: $0) })
            pip = binding
            binding.sync()
        }
        .onChange(of: controller.pictureSourceRevision) { pip?.sync() }
        .onDisappear {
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
