import Playback
import SwiftUI

/// The TV Multiview tab. It renders the injected session (never creates one) with the constant four-tile limit, so no
/// tile is ever hidden. One stable `ForEach(tile.id)` inside an `AnyLayout`: switching Grid / Focus swaps only the
/// layout, never a tile's identity or engine. The `AudioSessionNotice` sits above both the tiles and the empty state.
struct TVMultiviewView: View {
    @Environment(PlaybackCoordinator.self) private var coordinator
    @State private var commands = TVMultiviewCommands()
    @FocusState private var focusedTileID: UUID?

    var body: some View {
        @Bindable var session = coordinator.multiview
        let visible = session.visibleTileIDs.compactMap { session.tile(id: $0) }
        let hasTiles = !session.tiles.isEmpty
        let arrangement = session.layout == .grid ? AnyLayout(MultiviewGridLayout()) : AnyLayout(MultiviewFocusLayout())
        Group {
            if hasTiles {
                ZStack {
                    Color.black.ignoresSafeArea()
                    VStack(spacing: 16) {
                        TVMultiviewControlBar(layout: $session.layout) { coordinator.stopAllTiles() }
                        arrangement {
                            ForEach(Array(visible.enumerated()), id: \.element.id) { index, tile in
                                TVMultiviewTile(
                                    tile: tile, index: index, isAudible: tile.id == session.audibleTileID,
                                    isHighlighted: tile.id == commands.highlightedTileID, tileCount: visible.count,
                                    commands: commands, focused: $focusedTileID)
                                    .layoutValue(key: MultiviewFocusKey.self, value: tile.id == session.audibleTileID)
                            }
                        }
                        .focusSection()
                        .defaultFocus($focusedTileID, visible.first?.id)
                    }
                    .padding(.bottom, 20)
                }
                .environment(\.colorScheme, .dark)
            } else {
                MultiviewEmptyState()
            }
        }
        .safeAreaInset(edge: .top) { AudioSessionNotice() }
        // TV-scoped binding (not the phone's unscoped one): a stale dismissal never clears a newer picker.
        .sheet(item: TVSwapDismissal.binding(coordinator: coordinator)) { route in
            TVStreamPicker(tileID: route.tileID)
        }
        .toolbarColorScheme(MultiviewChromePolicy.forcesDarkChrome(hasTiles: hasTiles) ? .dark : nil, for: .tabBar)
        .onChange(of: focusedTileID) { _, id in commands.focusChanged(to: id) }
        .onChange(of: session.tiles.map(\.id)) { _, ids in commands.reconcile(tileIDs: ids) }
    }
}
