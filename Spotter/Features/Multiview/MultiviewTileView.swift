import Playback
import SwiftUI

/// One tile: video, score chrome, status and recovery. Tap, context menu and accessibility actions sit on this
/// container; the video surface never receives touches, so a video representable cannot swallow them.
struct MultiviewTileView: View {
    let tile: MultiviewTile
    let isAudible: Bool
    let showsChrome: Bool
    /// Tiles in the session; a single tile shows no audible border.
    var tileCount: Int = 2
    /// Called on a tap, so the owner can show the chrome and restart its quiet window.
    var onTap: () -> Void = {}
    /// Lifts the bottom stripe (never the video) clear of a bar floating over this tile.
    var stripeBottomInset: CGFloat = 0
    @State private var tileHeight: CGFloat = .infinity
    @State private var stripeHeight: CGFloat = 0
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
                    channelName: controller.currentCandidate.channel.name, scoreText: scoreText,
                    sourceName: controller.currentCandidate.sourceName, isAudible: isAudible,
                    isMuted: coordinator.multiview.isAudioMuted)
                    .onGeometryChange(for: CGFloat.self, of: { $0.size.height }) { stripeHeight = $0 }
                    .padding(.bottom, MultiviewStripeInset.clamped(
                        stripeBottomInset, tileHeight: tileHeight, stripeHeight: stripeHeight,
                        edgeInset: MultiviewChromePolicy.tileReadoutInset(tileHeight: tileHeight)))
            }
            // The readout sits inside the tile's inner inset (clear of the rounded corners and the audible border).
            .safeAreaPadding(MultiviewChromePolicy.tileReadoutInset(tileHeight: tileHeight))
            .onGeometryChange(for: CGFloat.self, of: { $0.size.height }) { tileHeight = $0 }
            .opacity(showsChrome ? 1 : 0)
        }
        .clipShape(.rect(cornerRadius: 10))
        .overlay {
            if MultiviewChromePolicy.showsAudibleBorder(tileCount: tileCount, isAudible: isAudible) {
                RoundedRectangle(cornerRadius: 10)
                    .strokeBorder(.white.opacity(0.4), lineWidth: 1.5)
                    .opacity(showsChrome ? 1 : 0)
                    .allowsHitTesting(false)
            }
        }
        .contentShape(.rect)
        .onTapGesture {
            onTap()
            select()
        }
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
        .accessibilityAction {
            onTap()
            select()
        }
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
