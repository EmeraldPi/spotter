import Playback
import SwiftUI

/// Retained assignments that do not fit the current viewport. Choosing one brings it on screen with audio.
struct MultiviewOtherStreamsMenu: View {
    let hiddenTiles: [MultiviewTile]
    @Environment(PlaybackCoordinator.self) private var coordinator

    var body: some View {
        HStack {
            Text("Rotate to see all \(hiddenTiles.count + coordinator.multiview.visibleTileIDs.count) streams.")
                .font(.footnote)
                .foregroundStyle(.secondary)
            Spacer()
            Menu("Other streams", systemImage: "rectangle.stack") {
                ForEach(hiddenTiles) { tile in
                    Button(tile.controller.currentCandidate.channel.name) {
                        let id = tile.id
                        Task { await coordinator.selectAudio(tileID: id) }
                    }
                    .disabled(!coordinator.multiview.isPlayable(tileID: tile.id))
                }
            }
            .font(.footnote)
        }
        .padding(.horizontal)
        .padding(.vertical, 6)
        .accessibilityElement(children: .contain)
    }
}
