import Playback
import SwiftUI

/// One TV Multiview tile: bare video, with its controls on top while `showsControls`.
struct TVMultiviewTile: View {
    let tile: MultiviewTile
    let index: Int
    let layout: MultiviewLayout
    let isAudible: Bool
    let isPinned: Bool
    let showsControls: Bool
    /// A tile that covers the whole screen has square corners.
    let fillsScreen: Bool
    /// The big tile, with small ones over its lower part.
    let isUnderOthers: Bool
    var focus: FocusState<TVMultiviewFocus?>.Binding
    let onAction: (TVTileAction) -> Void

    var body: some View {
        let radius: CGFloat = fillsScreen ? 0 : 16
        // The layout alone sizes a tile; content that doesn't fit is clipped instead of growing it.
        Color.black
            .overlay { PlaybackSurface(controller: tile.controller).allowsHitTesting(false) }
            .overlay {
                // Hidden under the controls, which show a failure themselves.
                if !(showsControls && focus.wrappedValue?.tileID == tile.id) {
                    TVTileStatusOverlay(controller: tile.controller)
                }
            }
            .overlay {
                if showsControls {
                    TVMultiviewTileControls(
                        tile: tile, layout: layout, isAudible: isAudible, isPinned: isPinned,
                        isUnderOthers: isUnderOthers, focus: focus, onAction: onAction)
                }
            }
            .clipShape(.rect(cornerRadius: radius))
            .background {
                RoundedRectangle(cornerRadius: radius).fill(.black).shadow(color: .black.opacity(0.4), radius: 12, y: 4)
            }
            .accessibilityElement(children: .contain)
            .accessibilityLabel(accessibilityName)
            .accessibilityValue(isAudible ? "Audio selected" : "Muted")
            .accessibilityIdentifier("multiview-tile.\(index)")
    }

    private var accessibilityName: String {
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
            channelName: controller.currentCandidate.channel.name, scoreText: MultiviewScoreOverlay.text(game: tile.game),
            sourceName: controller.currentCandidate.sourceName, statusText: status)
    }
}
