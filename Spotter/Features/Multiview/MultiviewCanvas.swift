import Playback
import SwiftUI

/// Arranges the on-screen tiles. One stable `ForEach` subtree: switching Grid/Focus swaps only the layout, so tile
/// identity (and therefore every engine) is untouched.
///
/// The canvas always fills the full container height (it ignores the bottom safe area), so showing or hiding the tab bar
/// never resizes or moves a video tile. `overlayHeight` is how much of the canvas bottom a floating bar covers; only
/// stripes lift for it.
struct MultiviewCanvas: View {
    let tiles: [MultiviewTile]
    let layout: MultiviewLayout
    let audibleTileID: UUID?
    /// Owned by `MultiviewView`, so the navigation toolbar fades with the tile chrome.
    let chrome: AutoHidingVisibility
    var overlayHeight: CGFloat = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOverEnabled
    @State private var canvasSize: CGSize = .zero

    var body: some View {
        let arrangement = layout == .grid ? AnyLayout(MultiviewGridLayout()) : AnyLayout(MultiviewFocusLayout())
        let insets = stripeInsets()
        let showsChrome = MultiviewChromePolicy.showsChrome(chromeVisible: chrome.isVisible, voiceOverEnabled: voiceOverEnabled)
        arrangement {
            ForEach(Array(tiles.enumerated()), id: \.element.id) { index, tile in
                MultiviewTileView(
                    tile: tile, isAudible: tile.id == audibleTileID, showsChrome: showsChrome,
                    tileCount: tiles.count,
                    onTap: { chrome.interact() }, stripeBottomInset: insets[index])
                    .layoutValue(key: MultiviewFocusKey.self, value: tile.id == audibleTileID)
            }
        }
        // Empty canvas (the gaps between tiles) sits under the tiles, so only taps no tile claims reach it.
        .background { Color.black.contentShape(.rect).onTapGesture { chrome.hideNow() } }
        .onGeometryChange(for: CGSize.self, of: \.size) { canvasSize = $0 }
        .animation(reduceMotion ? nil : .smooth, value: showsChrome)
        .onAppear { chrome.interact() }
        .onDisappear { chrome.cancel() }
    }

    private func stripeInsets() -> [CGFloat] {
        let focus = tiles.firstIndex { $0.id == audibleTileID } ?? 0
        let frames =
            layout == .grid
            ? MultiviewGridLayout.frames(count: tiles.count, in: canvasSize)
            : MultiviewFocusLayout.frames(count: tiles.count, focus: focus, in: canvasSize)
        return MultiviewStripeInset.insets(frames: frames, canvasHeight: canvasSize.height, overlay: overlayHeight)
    }
}
