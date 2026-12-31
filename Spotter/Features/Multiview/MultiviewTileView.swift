import Playback
import SwiftUI

/// One tile: bare video with rounded corners, its status and recovery, and (after a tap) its controls. The tap sits on
/// this container; the video surface never receives touches, so a video representable cannot swallow them.
struct MultiviewTileView: View {
    static let cornerRadius: CGFloat = 12
    let tile: MultiviewTile
    let isAudible: Bool
    /// Nil outside the featured layout, where nothing can be pinned.
    let isPinned: Bool?
    let showsControls: Bool
    let onTap: () -> Void
    /// A control was used, so the owner restarts the quiet window.
    let onInteract: () -> Void
    @Environment(PlaybackCoordinator.self) private var coordinator

    var body: some View {
        let controller = tile.controller
        // The layout alone sizes a tile; content that doesn't fit is clipped instead of growing it.
        Color.black.overlay {
            video
        }
        .overlay {
            if showsControls {
                MultiviewTileControls(
                    tileID: tile.id, channelName: controller.currentCandidate.channel.name, isAudible: isAudible,
                    isPinned: isPinned, onInteract: onInteract)
                    .transition(.opacity)
            }
        }
        .clipShape(.rect(cornerRadius: Self.cornerRadius))
        .background {
            RoundedRectangle(cornerRadius: Self.cornerRadius).fill(.black).shadow(color: .black.opacity(0.4), radius: 6, y: 2)
        }
    }

    /// The video and its status: one accessibility element carrying every tile action, so VoiceOver needs no controls.
    private var video: some View {
        let controller = tile.controller
        let scoreText = MultiviewScoreOverlay.text(game: tile.game)
        return ZStack {
            Color.black
            PlaybackSurface(controller: controller)
                .allowsHitTesting(false)
            // Hidden under the controls: they would overlap in a small tile.
            if !showsControls { MultiviewTileStatusView(tileID: tile.id, controller: controller) }
        }
        .contentShape(.rect)
        .onTapGesture(perform: onTap)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityName(scoreText: scoreText))
        .accessibilityValue(isAudible ? "Audio selected" : "Muted")
        .accessibilityAddTraits(isAudible ? [.isButton, .isSelected] : .isButton)
        .accessibilityAction {
            onTap()
            select()
        }
        .accessibilityAction(named: "Replace Stream") { coordinator.requestSwap(tileID: tile.id) }
        .accessibilityAction(named: "Remove") { coordinator.removeTile(tileID: tile.id) }
        .accessibilityActions {
            if isPinned == false {
                Button("Pin") { pin() }
            }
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

    private func pin() {
        let id = tile.id
        Task { await coordinator.pin(tileID: id) }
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
        let status: String? =
            switch controller.status {
            case .loading: "Loading"
            case .rebuffering: "Buffering"
            case .reconnecting: controller.recoveryMessage ?? "Reconnecting"
            case .failed: controller.problem?.message ?? "Failed"
            case .ended: "Stream ended"
            case .idle, .playing, .paused: nil
            }
        return MultiviewTileReadout.accessibilityLabel(
            channelName: controller.currentCandidate.channel.name, scoreText: scoreText,
            sourceName: controller.currentCandidate.sourceName, statusText: status)
    }
}
