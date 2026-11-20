import Playback
import SwiftUI

/// Arranges the on-screen tiles. One stable `ForEach` subtree: switching Grid/Focus swaps only the layout, so tile
/// identity (and therefore every engine) is untouched.
struct MultiviewCanvas: View {
    let tiles: [MultiviewTile]
    let layout: MultiviewLayout
    let audibleTileID: UUID?

    var body: some View {
        let arrangement = layout == .grid ? AnyLayout(MultiviewGridLayout()) : AnyLayout(MultiviewFocusLayout())
        arrangement {
            ForEach(tiles) { tile in
                MultiviewTileView(tile: tile, isAudible: tile.id == audibleTileID)
                    .layoutValue(key: MultiviewFocusKey.self, value: tile.id == audibleTileID)
            }
        }
        .background(.black)
    }
}
