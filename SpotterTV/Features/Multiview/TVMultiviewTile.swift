import Playback
import SwiftUI

/// One TV Multiview tile. The focusable thing is the Button itself (`.focused` is bound to it by stable tile ID), so
/// focus on the tile, not on a label or the video surface, drives the highlight. The surface never takes hit tests.
/// Select = click = "move audio here"; the long-press menu offers Swap / Remove (and Retry / Try next when failed).
struct TVMultiviewTile: View {
    let tile: MultiviewTile
    let index: Int
    let isAudible: Bool
    let isHighlighted: Bool
    let tileCount: Int
    let commands: TVMultiviewCommands
    var focused: FocusState<UUID?>.Binding
    @Environment(PlaybackCoordinator.self) private var coordinator

    var body: some View {
        let controller = tile.controller
        let scoreText = MultiviewScoreOverlay.text(game: tile.game)
        let sourceName = controller.currentCandidate.sourceName
        let channelName = controller.currentCandidate.channel.name
        let items = TVTileMenuItem.items(
            status: controller.status, canStartCurrentCandidate: controller.canStartCurrentCandidate,
            hasNextStream: coordinator.multiview.hasNextStream(tileID: tile.id))
        ZStack {
            Button {
                let id = tile.id
                Task { await commands.click(tileID: id, coordinator: coordinator) }
            } label: {
                ZStack {
                    Color.black
                    PlaybackSurface(controller: controller)
                        .allowsHitTesting(false)
                    TVTileStatusOverlay(controller: controller)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .overlay {
                    if MultiviewChromePolicy.showsAudibleBorder(tileCount: tileCount, isAudible: isAudible) {
                        RoundedRectangle(cornerRadius: 12)
                            .strokeBorder(.white.opacity(0.4), lineWidth: 3)
                            .allowsHitTesting(false)
                    }
                }
                .clipShape(.rect(cornerRadius: 12))
            }
            .buttonStyle(TVTileButtonStyle())
            .focused(focused, equals: tile.id)
            .contextMenu {
                TVTileMenuButtons(items: items) { perform($0) }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(accessibilityName(scoreText: scoreText))
            .accessibilityValue(isAudible ? "Audio selected" : "Muted")
            .accessibilityAddTraits(isAudible ? .isSelected : [])
            .accessibilityActions {
                TVTileMenuButtons(items: items) { perform($0) }
            }
            .accessibilityIdentifier("multiview-tile.\(index)")

            if isHighlighted {
                TVTileHighlight(
                    index: index, channelName: channelName, scoreText: scoreText, sourceName: sourceName,
                    isAudible: isAudible, isMuted: coordinator.multiview.isAudioMuted)
            }
        }
    }

    private func perform(_ item: TVTileMenuItem) {
        let id = tile.id
        Task { await commands.perform(item, tileID: id, coordinator: coordinator) }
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
