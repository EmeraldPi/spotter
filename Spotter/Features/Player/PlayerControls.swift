import Playback
import SwiftUI

/// Always-visible chrome: Close and Info/Add on top, Play/Pause and Mute at the bottom. Nothing auto-hides, so Close
/// stays reachable while loading, rebuffering or reconnecting. Starts go through the coordinator.
struct PlayerControls: View {
    let controller: PlaybackController
    let onClose: () -> Void
    let onAdd: () -> Void
    @Environment(PlaybackCoordinator.self) private var coordinator
    @State private var showsInfo = false

    var body: some View {
        VStack {
            HStack(spacing: 12) {
                ControlButton(title: "Close player", systemImage: "xmark", action: onClose)
                Text(controller.currentCandidate.channel.name)
                    .font(.headline)
                    .lineLimit(1)
                    .foregroundStyle(.white)
                Spacer()
                ControlButton(title: "Stream information", systemImage: "info.circle") { showsInfo = true }
                ControlButton(title: "Add to Multiview", systemImage: "plus.rectangle.on.rectangle", action: onAdd)
            }
            Spacer()
            HStack(spacing: 16) {
                ControlButton(
                    title: controller.wantsToPlay ? "Pause" : "Play",
                    systemImage: controller.wantsToPlay ? "pause.fill" : "play.fill",
                    value: controller.wantsToPlay ? "Playing" : "Paused"
                ) {
                    let id = controller.id
                    let play = !controller.wantsToPlay
                    Task { await coordinator.setPlaying(singleID: id, playing: play) }
                }
                ControlButton(
                    title: controller.isMuted ? "Unmute" : "Mute",
                    systemImage: controller.isMuted ? "speaker.slash.fill" : "speaker.wave.2.fill",
                    value: controller.isMuted ? "Muted" : "Sound on"
                ) {
                    controller.setVolume(controller.isMuted ? 1 : 0)
                }
            }
        }
        .padding()
        .sheet(isPresented: $showsInfo) { StreamInfoView(candidate: controller.currentCandidate) }
    }
}

private struct ControlButton: View {
    let title: String
    let systemImage: String
    var value: String?
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.title3)
                .frame(minWidth: 44, minHeight: 44)
        }
        .buttonStyle(.glass)
        .buttonBorderShape(.circle)
        .accessibilityLabel(title)
        .accessibilityValue(value ?? "")
    }
}
