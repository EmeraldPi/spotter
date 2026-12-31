import Playback
import SwiftUI

struct MultiviewTileButtonRow: View {
    let tileID: UUID
    let isAudible: Bool
    let isPinned: Bool?
    let size: MultiviewTileButtonSize
    let onInteract: () -> Void
    @Environment(PlaybackCoordinator.self) private var coordinator

    var body: some View {
        HStack(alignment: .top, spacing: size.spacing) {
            Button("Unmute", systemImage: "speaker.wave.2.fill") {
                onInteract()
                Task { await coordinator.selectAudio(tileID: tileID) }
            }
            .disabled(isAudible || !coordinator.multiview.isPlayable(tileID: tileID))
            Button("Replace", systemImage: "arrow.left.arrow.right") {
                onInteract()
                coordinator.requestSwap(tileID: tileID)
            }
            Button("Close", systemImage: "xmark") {
                onInteract()
                coordinator.removeTile(tileID: tileID)
            }
            if let isPinned {
                Button("Pin", systemImage: isPinned ? "pin.fill" : "pin") {
                    onInteract()
                    Task { await coordinator.pin(tileID: tileID) }
                }
                .disabled(isPinned)
            }
        }
        .buttonStyle(MultiviewTileButtonStyle(size: size))
    }
}
