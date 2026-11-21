import Playback
import SwiftUI

/// The Multiview tab. Renders the injected session; never creates one, never owns the viewport limit.
struct MultiviewView: View {
    @Environment(PlaybackCoordinator.self) private var coordinator
    @State private var confirmsStopAll = false
    @State private var chrome = AutoHidingVisibility()
    @State private var bottomSafeInset: CGFloat = 0
    @State private var menuHeight: CGFloat = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOverEnabled

    var body: some View {
        @Bindable var session = coordinator.multiview
        let visible = session.visibleTileIDs.compactMap { session.tile(id: $0) }
        let hidden = session.tiles.filter { !session.visibleTileIDs.contains($0.id) }
        NavigationStack {
            Group {
                if session.tiles.isEmpty {
                    MultiviewEmptyState()
                } else {
                    // The canvas fills the whole screen edge to edge (under the status bar, nav toolbar and tab bar), so
                    // no chrome state ever moves a video pixel. The (safe-area-respecting) placeholder only supplies the size.
                    Color.clear
                        .overlay {
                            MultiviewCanvas(
                                tiles: visible, layout: session.layout, audibleTileID: session.audibleTileID,
                                chrome: chrome, overlayHeight: bottomSafeInset + (hidden.isEmpty ? 0 : menuHeight)
                            )
                            .ignoresSafeArea(.container, edges: [.top, .bottom])
                        }
                        .overlay(alignment: .top) {
                            // Above video, below the status bar and toolbar; persistent (never fades with chrome).
                            MultiviewTopScrim().ignoresSafeArea(.container, edges: .top)
                        }
                        .overlay(alignment: .bottom) {
                            if !hidden.isEmpty {
                                MultiviewOtherStreamsMenu(hiddenTiles: hidden)
                                    .background(.regularMaterial)
                                    .onGeometryChange(for: CGFloat.self, of: { $0.size.height }) { menuHeight = $0 }
                            }
                        }
                        .onGeometryChange(for: CGFloat.self, of: { $0.safeAreaInsets.bottom }) { bottomSafeInset = $0 }
                }
            }
            .safeAreaInset(edge: .top) { AudioSessionNotice() }
            .toolbarTitleDisplayMode(.inline)
            .toolbar {
                // A custom principal title (no system navigation title) so it fades with the rest of the chrome.
                // Opacity only, like the buttons, so the bar and canvas never relayout. Always shown when empty.
                ToolbarItem(placement: .principal) {
                    Text("Multiview")
                        .font(.headline)
                        .shadow(color: .black.opacity(0.6), radius: 3, y: 1)
                        .accessibilityAddTraits(.isHeader)
                        .opacity(session.tiles.isEmpty || chrome.isVisible ? 1 : 0)
                }
                .sharedBackgroundVisibility(.hidden)
                if !session.tiles.isEmpty {
                    // The toolbar fades by opacity so the top bar never relayouts. While faded, the first tap only reveals (no accidental
                    // Stop All / layout change); the bar's title is unchanged.
                    ToolbarItem(placement: .topBarLeading) {
                        Button("Stop All", role: .destructive) {
                            chrome.revealOrPerform { confirmsStopAll = true }
                        }
                        .opacity(chrome.isVisible ? 1 : 0)
                    }
                    .sharedBackgroundVisibility(chrome.isVisible ? .automatic : .hidden)
                    ToolbarItem(placement: .topBarTrailing) {
                        MultiviewLayoutPicker(
                            selection: Binding(
                                get: { session.layout },
                                set: { newValue in chrome.revealOrPerform { session.layout = newValue } })
                        )
                        .opacity(chrome.isVisible ? 1 : 0)
                    }
                    .sharedBackgroundVisibility(.hidden)
                }
            }
            // Scoped to this tab's content: other tabs apply their own bar visibility, so leaving never strands it.
            .toolbarVisibility(
                MultiviewChromePolicy.showsTabBar(
                    hasTiles: !session.tiles.isEmpty, chromeVisible: chrome.isVisible,
                    voiceOverEnabled: voiceOverEnabled) ? .visible : .hidden,
                for: .tabBar
            )
            .animation(reduceMotion ? nil : .smooth, value: chrome.isVisible)
            .onAppear { chrome.interact() }
            .onDisappear { chrome.cancel() }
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
