import Playback
import SwiftUI

/// The Multiview tab. Renders the injected session; never creates one, never owns the viewport limit.
/// While the chrome shows, the control bar takes its own space and the tiles shrink to fit above it.
/// On iPhone the control bar replaces the tab bar while streams are open; iPad keeps both.
struct MultiviewView: View {
    @Environment(PlaybackCoordinator.self) private var coordinator
    @Environment(\.openTab) private var openTab
    @State private var confirmsClose = false
    @State private var chrome = AutoHidingVisibility()
    @State private var isPortrait = true
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOverEnabled

    var body: some View {
        let session = coordinator.multiview
        let hasTiles = !session.tiles.isEmpty
        let isPhone = UIDevice.current.isPhone
        let showsChrome = MultiviewChromePolicy.showsChrome(chromeVisible: chrome.isVisible, voiceOverEnabled: voiceOverEnabled)
        Group {
            if hasTiles {
                MultiviewCanvas(
                    tiles: session.visibleTileIDs.compactMap { session.tile(id: $0) },
                    layout: isPortrait ? .grid : session.layout, isPortrait: isPortrait,
                    audibleTileID: session.audibleTileID, pinnedTileID: session.pinnedTileID,
                    showsChrome: showsChrome, chrome: chrome)
                    .padding(.horizontal, 8)
                    .safeAreaInset(edge: .bottom, spacing: 4) {
                        if showsChrome {
                            MultiviewControlBar(
                                layout: isPortrait ? .grid : session.layout,
                                showsGames: isPhone, canChangeLayout: !isPortrait,
                                onGames: { openTab(.games) },
                                onLayout: { chrome.interact(); session.layout = session.layout == .grid ? .focus : .grid },
                                onClose: { chrome.interact(); confirmsClose = true })
                                .transition(.opacity)
                        }
                    }
            } else {
                MultiviewEmptyState()
            }
        }
        .safeAreaInset(edge: .top) { AudioSessionNotice().safeAreaPadding(.horizontal, 16) }
        .background { MultiviewBackdrop(hasTiles: hasTiles) }
        // The whole screen, not the space left by the bars, so showing them never flips the orientation.
        .background {
            Color.clear.ignoresSafeArea()
                .onGeometryChange(for: Bool.self, of: { $0.size.height >= $0.size.width }) { isPortrait = $0 }
        }
        // Scoped to this tab's content: other tabs apply their own bar visibility, so leaving never strands it.
        .toolbarVisibility(
            MultiviewChromePolicy.showsTabBar(
                hasTiles: hasTiles, chromeVisible: chrome.isVisible, voiceOverEnabled: voiceOverEnabled,
                controlBarReplacesTabBar: isPhone)
                ? .visible : .hidden,
            for: .tabBar
        )
        // Readable chrome over active video; the empty state inherits the global appearance.
        .toolbarColorScheme(MultiviewChromePolicy.forcesDarkChrome(hasTiles: hasTiles) ? .dark : nil, for: .tabBar)
        .animation(reduceMotion ? nil : .smooth, value: showsChrome)
        .onAppear { chrome.interact() }
        #if DEBUG
        // `-SpotterChromeRevealDemo`: re-reveals the chrome 8 s in (after the auto-fade), for animation-timing video capture.
        .task {
            guard ProcessInfo.processInfo.arguments.contains("-SpotterChromeRevealDemo") else { return }
            try? await Task.sleep(for: .seconds(8))
            chrome.interact()
        }
        #endif
        .onDisappear { chrome.cancel() }
        .sheet(item: MultiviewPresentation.swap(coordinator: coordinator)) { route in
            MultiviewStreamPicker(tileID: route.tileID)
        }
        .confirmationDialog("Close Multiview?", isPresented: $confirmsClose, titleVisibility: .visible) {
            Button("Stop All Streams", role: .destructive) { coordinator.stopAllTiles() }
        } message: {
            Text("This stops and clears every stream.")
        }
    }
}
