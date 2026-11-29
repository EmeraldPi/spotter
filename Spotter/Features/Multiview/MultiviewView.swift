import Playback
import SwiftUI

/// The Multiview tab. Renders the injected session; never creates one, never owns the viewport limit.
struct MultiviewView: View {
    @Environment(PlaybackCoordinator.self) private var coordinator
    @State private var confirmsStopAll = false
    @State private var chrome = AutoHidingVisibility()
    /// Tab bar height, sampled only while chrome is visible so stripes never move across a fade.
    @State private var tabBarInset = ChromeBoundInset()
    /// Latest live bottom safe inset, tracked always; the stored inset catches up to it when chrome becomes visible.
    @State private var liveBottomInset: CGFloat = 0
    @State private var menuHeight: CGFloat = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOverEnabled
    @Environment(\.verticalSizeClass) private var verticalSizeClass

    var body: some View {
        @Bindable var session = coordinator.multiview
        let visible = session.visibleTileIDs.compactMap { session.tile(id: $0) }
        let hidden = session.tiles.filter { !session.visibleTileIDs.contains($0.id) }
        let showsChrome = MultiviewChromePolicy.showsChrome(chromeVisible: chrome.isVisible, voiceOverEnabled: voiceOverEnabled)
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
                                chrome: chrome, overlayHeight: tabBarInset.value + (hidden.isEmpty ? 0 : menuHeight)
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
                        .onGeometryChange(for: CGFloat.self, of: { $0.safeAreaInsets.bottom }) {
                            liveBottomInset = $0
                            tabBarInset.sample(live: $0, chromeVisible: showsChrome)
                        }
                }
            }
            .background { MultiviewBackdrop(hasTiles: !session.tiles.isEmpty) }
            // Horizontal inset here (not in the notice, which tvOS shares): clear of the Dynamic Island / side insets in landscape.
            .safeAreaInset(edge: .top) { AudioSessionNotice().safeAreaPadding(.horizontal, 16) }
            .toolbar {
                if !session.tiles.isEmpty {
                    // The toolbar fades by opacity so the top bar never relayouts. While faded, the first tap only reveals (no accidental
                    // Stop All / layout change). The tab has no title.
                    ToolbarItem(placement: .topBarLeading) {
                        Button(role: .destructive) {
                            chrome.revealOrPerform(performsWhileHidden: voiceOverEnabled) { confirmsStopAll = true }
                        } label: {
                            // Native toolbar pill metrics (measured, 1206 px screenshot): 44 pt tall (32 in compact-height landscape, where the bar is shorter), 16 pt horizontal padding, body label.
                            Text("Stop All")
                                .foregroundStyle(.red)
                                .padding(.horizontal, 16)
                                .frame(minHeight: MultiviewChromePolicy.toolbarPillMinHeight(compactHeight: verticalSizeClass == .compact))
                                .glassEffect(.regular.interactive(), in: .capsule)
                                .contentShape(.capsule)
                        }
                        .buttonStyle(.plain)
                        .fixedSize()
                        .opacity(showsChrome ? 1 : 0)
                        .accessibilityHidden(!showsChrome)
                    }
                    // Constant: the pill is the glass button style's own (inside the item), so it fades with the label; the
                    // system toolbar pill ignores content opacity and would stay behind.
                    .sharedBackgroundVisibility(.hidden)
                    ToolbarItem(placement: .topBarTrailing) {
                        MultiviewLayoutPicker(
                            selection: Binding(
                                get: { session.layout },
                                set: { newValue in chrome.revealOrPerform(performsWhileHidden: voiceOverEnabled) { session.layout = newValue } })
                        )
                        .opacity(showsChrome ? 1 : 0)
                        .accessibilityHidden(!showsChrome)
                    }
                    // Constant: the owned replica draws its own glass track inside the item (so it fades with the labels); the item's shared background stays hidden.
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
            // Readable chrome over active video; the empty state inherits the global appearance.
            .toolbarColorScheme(MultiviewChromePolicy.forcesDarkChrome(hasTiles: !session.tiles.isEmpty) ? .dark : nil, for: .navigationBar, .tabBar)
            .animation(reduceMotion ? nil : .smooth, value: showsChrome)
            .onChange(of: showsChrome) { _, shows in
                // Show-time catch-up: a hidden-state rotation/resize may not change the inset again once shown.
                tabBarInset.sample(live: liveBottomInset, chromeVisible: shows)
            }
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
            .confirmationDialog("Stop all streams?", isPresented: $confirmsStopAll, titleVisibility: .visible) {
                Button("Stop All", role: .destructive) { coordinator.stopAllTiles() }
            } message: {
                Text("This clears every stream from Multiview.")
            }
        }
    }
}
