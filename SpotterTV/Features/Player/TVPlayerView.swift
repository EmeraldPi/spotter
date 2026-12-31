import Playback
import SwiftUI

/// The full-screen TV player. It is a stable container: the marker (`tv-player`), the surface, the status overlay and
/// the stream-information sheet all live here, so chrome fading never removes a presenter. Menu on the remote dismisses
/// the cover and the shared binding ends in `closeSingle(id:)` of the presented controller; nothing here stops an engine.
///
/// Controls are removed (not faded) when hidden, because an `opacity(0)` button would still take focus. While hidden the
/// root takes focus, so Select, the arrows and Play/Pause reach it and reveal the controls again.
struct TVPlayerView: View {
    let controller: PlaybackController
    @Environment(PlaybackCoordinator.self) private var coordinator
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOverEnabled
    @State private var chrome = AutoHidingVisibility()
    @State private var showsInfo = false
    @FocusState private var focusedControl: TVPlayerControls.Control?
    @FocusState private var rootFocused: Bool

    var body: some View {
        // VoiceOver users cannot rely on the fade, so the controls stay then.
        let showsControls = chrome.isVisible || voiceOverEnabled
        ZStack {
            // The chooser's presenter: a stable view (never removed with the controls), apart from the info sheet's.
            Color.black.ignoresSafeArea()
                .sheet(item: MultiviewPresentation.admission(coordinator: coordinator, presenter: .player), onDismiss: restoreAfterChooser) { addition in
                    TVReplacementChooser(addition: addition).id(addition.id)
                }
            PlaybackSurface(controller: controller)
                .allowsHitTesting(false)
                .ignoresSafeArea()
            // Lifted clear of the bottom row while the controls are showing.
            PlayerSubtitleOverlay(
                controller: controller, bottomInset: showsControls ? 190 : 20, pictureClearance: showsControls ? 190 : 0)
            PlayerStatusOverlay(controller: controller)
            if !showsControls {
                // The only focus target while the controls are removed: Select, the arrows and Play/Pause reach it.
                // A dedicated layer (not the container) so shown controls keep ordinary directional navigation.
                Color.clear
                    .contentShape(.rect)
                    .focusable()
                    .focused($rootFocused)
                    .onTapGesture { chrome.interact() }
                    .onMoveCommand { _ in chrome.interact() }
                    .onAppear { rootFocused = true }
                    .accessibilityHidden(true)
            }
            if showsControls {
                TVPlayerControls(
                    controller: controller, focus: $focusedControl,
                    onClose: { coordinator.closeSingle(id: controller.id) },
                    onShowInfo: { showsInfo = true },
                    onAdd: {
                        let id = controller.id
                        let request = controller.request
                        Task { await coordinator.addToMultiview(request, fromSingleID: id) }
                    },
                    onPick: { chrome.interact() })
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("tv-player")
        .onPlayPauseCommand {
            let id = controller.id
            let play = !controller.wantsToPlay
            chrome.interact()
            Task { await coordinator.setPlaying(singleID: id, playing: play) }
        }
        // A real move between controls restarts the quiet window. Losing focus (nil) because the controls were
        // removed must NOT: that would reveal them again at once.
        .onChange(of: focusedControl) { old, new in
            switch TVPlayerPolicy.window(from: old, to: new, isShown: chrome.isVisible) {
            case .normal: chrome.interact()
            case .menu: chrome.interact(for: .seconds(30))
            case nil: break
            }
        }
        .sheet(isPresented: $showsInfo, onDismiss: restoreAfterInfo) {
            TVStreamInfoView(controller: controller)
        }
        .onAppear { chrome.interact() }
        .onDisappear { chrome.cancel() }
        .preferredColorScheme(.dark)
    }

    /// The sheet was dismissed (Menu): a fresh quiet window, and focus back on the control that opened it. The controls
    /// may have been removed while the sheet was up, so the focus claim waits for them to be rendered again.
    private func restoreAfterInfo() { restoreFocus(to: .info) }

    /// The chooser was dismissed (Menu, Cancel): the same player stays; fresh controls, focus on Add (the opener).
    private func restoreAfterChooser() { restoreFocus(to: .add) }

    private func restoreFocus(to control: TVPlayerControls.Control) {
        chrome.interact()
        Task {
            try? await Task.sleep(for: .milliseconds(400))
            focusedControl = control
        }
    }
}
