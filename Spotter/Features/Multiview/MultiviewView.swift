import Playback
import SwiftUI

/// The Multiview tab. Renders the injected session; never creates one, never owns the viewport limit.
struct MultiviewView: View {
    @Environment(PlaybackCoordinator.self) private var coordinator
    @State private var confirmsStopAll = false

    var body: some View {
        @Bindable var session = coordinator.multiview
        let visible = session.visibleTileIDs.compactMap { session.tile(id: $0) }
        let hidden = session.tiles.filter { !session.visibleTileIDs.contains($0.id) }
        NavigationStack {
            Group {
                if session.tiles.isEmpty {
                    MultiviewEmptyState()
                } else {
                    VStack(spacing: 0) {
                        MultiviewCanvas(tiles: visible, layout: session.layout, audibleTileID: session.audibleTileID)
                        if !hidden.isEmpty {
                            MultiviewOtherStreamsMenu(hiddenTiles: hidden)
                        }
                    }
                }
            }
            .safeAreaInset(edge: .top) { AudioSessionNotice() }
            .navigationTitle("Multiview")
            .toolbarTitleDisplayMode(.inline)
            .toolbar {
                if !session.tiles.isEmpty {
                    ToolbarItem(placement: .topBarLeading) {
                        Button("Stop All", role: .destructive) { confirmsStopAll = true }
                    }
                    ToolbarItem(placement: .topBarTrailing) {
                        MultiviewLayoutPicker(selection: $session.layout)
                    }
                    .sharedBackgroundVisibility(.hidden)
                }
            }
            .sheet(item: MultiviewPresentation.swap(coordinator: coordinator)) { route in
                MultiviewStreamPicker(tileID: route.tileID)
            }
            .confirmationDialog("Stop all streams?", isPresented: $confirmsStopAll, titleVisibility: .visible) {
                Button("Stop All", role: .destructive) { coordinator.stopAllTiles() }
            } message: {
                Text("This clears every stream from Multiview.")
            }
        }
    }
}
