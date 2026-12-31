import Playback
import SwiftUI

/// Arranges the tiles. One stable `ForEach` subtree: changing the layout or the pinned tile only moves tiles, so tile
/// identity (and therefore every engine) is untouched.
struct MultiviewCanvas: View {
    let tiles: [MultiviewTile]
    /// `.grid` in portrait, whatever the session's choice.
    let layout: MultiviewLayout
    let isPortrait: Bool
    let audibleTileID: UUID?
    let pinnedTileID: UUID?
    let showsChrome: Bool
    let chrome: AutoHidingVisibility
    @State private var controlledTileID: UUID?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let arrangement =
            layout == .grid ? AnyLayout(MultiviewGridLayout(stacks: isPortrait)) : AnyLayout(MultiviewFeaturedLayout())
        arrangement {
            ForEach(tiles) { tile in
                let isPinned = tile.id == pinnedTileID
                MultiviewTileView(
                    tile: tile, isAudible: tile.id == audibleTileID, isPinned: layout == .focus ? isPinned : nil,
                    showsControls: showsChrome && tile.id == controlledTileID,
                    onTap: { tap(tile.id) }, onInteract: { chrome.interact() })
                    .layoutValue(key: MultiviewFocusKey.self, value: isPinned)
                    .zIndex(layout == .focus && !isPinned ? 1 : 0)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        // The gaps sit under the tiles, so only taps no tile claims reach them.
        .background {
            Color.clear.contentShape(.rect).onTapGesture {
                controlledTileID = nil
                chrome.toggle()
            }
        }
        .animation(reduceMotion ? nil : .smooth, value: layout)
        .animation(reduceMotion ? nil : .smooth, value: pinnedTileID)
        .animation(reduceMotion ? nil : .smooth, value: tiles.map(\.id))
        .animation(reduceMotion ? nil : .smooth, value: controlledTileID)
    }

    private func tap(_ id: UUID) {
        controlledTileID = MultiviewChromePolicy.controlledTile(
            tapped: id, current: controlledTileID, chromeVisible: chrome.isVisible)
        chrome.interact()
    }
}
