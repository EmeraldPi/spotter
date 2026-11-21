import Playback
import SwiftUI

/// Arranges the on-screen tiles. One stable `ForEach` subtree: switching Grid/Focus swaps only the layout, so tile
/// identity (and therefore every engine) is untouched.
struct MultiviewCanvas: View {
    let tiles: [MultiviewTile]
    let layout: MultiviewLayout
    let audibleTileID: UUID?
    /// Owned by `MultiviewView`, so the navigation toolbar fades with the tile chrome.
    let chrome: AutoHidingVisibility
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let arrangement = layout == .grid ? AnyLayout(MultiviewGridLayout()) : AnyLayout(MultiviewFocusLayout())
        arrangement {
            ForEach(tiles) { tile in
                MultiviewTileView(tile: tile, isAudible: tile.id == audibleTileID, showsChrome: chrome.isVisible,
                    onTap: { chrome.interact() })
                    .layoutValue(key: MultiviewFocusKey.self, value: tile.id == audibleTileID)
            }
        }
        // Empty canvas (the gaps between tiles) sits under the tiles, so only taps no tile claims reach it.
        .background { Color.black.contentShape(.rect).onTapGesture { chrome.hideNow() } }
        .animation(reduceMotion ? nil : .smooth, value: chrome.isVisible)
        .onAppear { chrome.interact() }
        .onDisappear { chrome.cancel() }
    }
}
