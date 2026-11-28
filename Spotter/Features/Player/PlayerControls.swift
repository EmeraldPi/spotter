import Playback
import SwiftUI

/// Close and Info/Add on top, Play/Pause and Mute at the bottom. `PlayerView` fades them after a quiet window (a tap
/// on the video toggles them); the status overlay never fades. Starts go through the coordinator.
struct PlayerControls: View {
    let controller: PlaybackController
    let onClose: () -> Void
    let onAdd: () -> Void
    /// A control was used: the owner restarts its quiet window.
    var onInteract: () -> Void = {}
    /// The Picture in Picture binding; nil in previews and before the view has appeared.
    var pip: PlayerPiPController?
    @Environment(PlaybackCoordinator.self) private var coordinator
    @State private var showsInfo = false
    @State private var picker: PlayerTrackPickerKind?

    var body: some View {
        VStack {
            HStack(spacing: 12) {
                PlayerControlButton(title: "Close player", systemImage: "xmark") { onInteract(); onClose() }
                Text(controller.currentCandidate.channel.name)
                    .font(.headline)
                    .lineLimit(1)
                    .foregroundStyle(.white)
                Spacer()
                AirPlayRoutePicker()
                    .frame(width: 44, height: 44)
                if let pip {
                    let state = PlayerPiPButtonState.make(isPossible: pip.isPossible, isActive: pip.isActive)
                    PlayerControlButton(title: state.title, systemImage: state.systemImage, value: state.value) {
                        onInteract()
                        pip.toggle()
                    }
                    .disabled(!state.isEnabled)
                    .accessibilityIdentifier(state.identifier)
                }
                PlayerControlButton(title: "Stream information", systemImage: "info.circle") { onInteract(); showsInfo = true }
                PlayerControlButton(title: "Add to Multiview", systemImage: "plus.rectangle.on.rectangle") {
                    onInteract()
                    onAdd()
                }
            }
            Spacer()
            HStack(spacing: 16) {
                if !controller.subtitleTracks.isEmpty {
                    PlayerControlButton(title: "Subtitles", systemImage: "captions.bubble") {
                        onInteract()
                        picker = .subtitles
                    }
                }
                if !controller.audioTracks.isEmpty {
                    PlayerControlButton(title: "Audio tracks", systemImage: "waveform") {
                        onInteract()
                        picker = .audio
                    }
                }
                PlayerControlButton(
                    title: controller.wantsToPlay ? "Pause" : "Play",
                    systemImage: controller.wantsToPlay ? "pause.fill" : "play.fill",
                    value: controller.wantsToPlay ? "Playing" : "Paused"
                ) {
                    onInteract()
                    let id = controller.id
                    let play = !controller.wantsToPlay
                    Task { await coordinator.setPlaying(singleID: id, playing: play) }
                }
                PlayerControlButton(
                    title: controller.isMuted ? "Unmute" : "Mute",
                    systemImage: controller.isMuted ? "speaker.slash.fill" : "speaker.wave.2.fill",
                    value: controller.isMuted ? "Muted" : "Sound on"
                ) {
                    onInteract()
                    controller.setVolume(controller.isMuted ? 1 : 0)
                }
            }
        }
        .padding()
        .sheet(isPresented: $showsInfo) { StreamInfoView(candidate: controller.currentCandidate) }
        .sheet(item: $picker) { PlayerTrackPicker(controller: controller, kind: $0) }
    }
}
