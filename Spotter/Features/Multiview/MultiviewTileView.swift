import Playback
import SwiftUI

/// One tile: video, score chrome, status and recovery. Tap, context menu and accessibility actions sit on this
/// container; the video surface never receives touches, so a video representable cannot swallow them.
struct MultiviewTileView: View {
    let tile: MultiviewTile
    let isAudible: Bool
    let showsChrome: Bool
    @Environment(PlaybackCoordinator.self) private var coordinator
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let controller = tile.controller
        let scoreText = MultiviewScoreOverlay.text(game: tile.game)
        ZStack {
            Color.black
            PlaybackSurface(controller: controller)
                .allowsHitTesting(false)
            MultiviewTileStatusView(tileID: tile.id, controller: controller)
            VStack {
                Spacer(minLength: 0)
                MultiviewTileChrome(
                    channelName: controller.currentCandidate.channel.name, scoreText: scoreText, isAudible: isAudible,
                    isMuted: coordinator.multiview.isAudioMuted)
            }
            .opacity(showsChrome ? 1 : 0)
        }
        .clipShape(.rect(cornerRadius: 10))
        .overlay {
            if isAudible {
                RoundedRectangle(cornerRadius: 10)
                    .strokeBorder(.white.opacity(0.4), lineWidth: 1.5)
                    .opacity(showsChrome ? 1 : 0)
                    .allowsHitTesting(false)
            }
        }
        .contentShape(.rect)
        .onTapGesture { select() }
        .contextMenu {
            if !isAudible {
                Button("Play audio", systemImage: "speaker.wave.2") { select() }
            }
            Button("Swap Stream", systemImage: "arrow.left.arrow.right") { coordinator.requestSwap(tileID: tile.id) }
            Button("Remove", systemImage: "xmark", role: .destructive) { coordinator.removeTile(tileID: tile.id) }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityName(scoreText: scoreText))
        .accessibilityValue(isAudible ? "Audio selected" : "Muted")
        .accessibilityAddTraits(isAudible ? [.isButton, .isSelected] : .isButton)
        .accessibilityAction { select() }
        .accessibilityAction(named: "Swap Stream") { coordinator.requestSwap(tileID: tile.id) }
        .accessibilityAction(named: "Remove") { coordinator.removeTile(tileID: tile.id) }
        .accessibilityActions {
            if tile.controller.status == .failed {
                Button("Retry") { retry() }
                if coordinator.multiview.hasNextStream(tileID: tile.id) {
                    Button("Try next stream") { tryNext() }
                }
            }
        }
    }

    private func select() {
        let id = tile.id
        Task { await coordinator.selectAudio(tileID: id) }
    }

    private func retry() {
        let id = tile.id
        Task { await coordinator.retry(tileID: id) }
    }

    private func tryNext() {
        let id = tile.id
        Task { await coordinator.tryNext(tileID: id) }
    }

    private func accessibilityName(scoreText: String) -> String {
        let controller = tile.controller
        var parts = [controller.currentCandidate.channel.name, scoreText]
        switch controller.status {
        case .loading: parts.append("Loading")
        case .rebuffering: parts.append("Buffering")
        case .reconnecting: parts.append(controller.recoveryMessage ?? "Reconnecting")
        case .failed: parts.append(controller.problem?.message ?? "Failed")
        case .ended: parts.append("Stream ended")
        case .idle, .playing, .paused: break
        }
        return parts.joined(separator: ", ")
    }
}
