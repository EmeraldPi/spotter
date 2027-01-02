import Playback
import SwiftUI

/// The TV Multiview tab. It renders the injected session (never creates one) with the constant four-tile limit, so no
/// tile is ever hidden. One stable `ForEach(tile.id)` inside an `AnyLayout`: switching layouts never touches a tile's
/// identity or engine.
///
/// The tile buttons, control bar and tab bar show together and go away after a quiet spell, leaving only video. They are
/// removed, not faded, so while they are gone one clear layer takes focus and any press brings them back. Back hides them.
struct TVMultiviewView: View {
    @Environment(PlaybackCoordinator.self) private var coordinator
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOverEnabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var chrome = AutoHidingVisibility(delay: .seconds(6))
    @State private var lastFocus: TVMultiviewFocus?
    @State private var reclaimsFocus = false
    @State private var confirmsClose = false
    @FocusState private var focus: TVMultiviewFocus?
    @FocusState private var hiddenLayerFocused: Bool

    var body: some View {
        let session = coordinator.multiview
        let hasTiles = !session.tiles.isEmpty
        let showsChrome = MultiviewChromePolicy.showsChrome(chromeVisible: chrome.isVisible, voiceOverEnabled: voiceOverEnabled)
        Group {
            if hasTiles {
                ZStack {
                    VStack(spacing: 20) {
                        tiles(showsChrome: showsChrome)
                        if showsChrome {
                            TVMultiviewControlBar(
                                layout: session.layout, focus: $focus,
                                onLayout: { chrome.interact(); session.layout = session.layout.next },
                                onClose: { chrome.interact(); confirmsClose = true })
                                .padding(.bottom, 40)
                                .onAppear(perform: reclaimFocus)
                        }
                    }
                    .padding(.horizontal, showsChrome ? 40 : session.layout == .side ? 24 : 0)
                    // VoiceOver keeps the controls up, so there Back stays the system's.
                    .onExitCommand(perform: voiceOverEnabled ? nil : { chrome.hideNow() })
                    if !showsChrome { hiddenLayer }
                }
                // With the controls up the top edge stays below the tab bar.
                .ignoresSafeArea(edges: showsChrome ? [.horizontal, .bottom] : .all)
                .environment(\.colorScheme, .dark)
            } else {
                MultiviewEmptyState()
            }
        }
        .safeAreaInset(edge: .top) { AudioSessionNotice() }
        .background { MultiviewBackdrop(hasTiles: hasTiles) }
        .toolbarVisibility(
            MultiviewChromePolicy.showsTabBar(
                hasTiles: hasTiles, chromeVisible: chrome.isVisible, voiceOverEnabled: voiceOverEnabled)
                ? .visible : .hidden,
            for: .tabBar
        )
        .toolbarColorScheme(MultiviewChromePolicy.forcesDarkChrome(hasTiles: hasTiles) ? .dark : nil, for: .tabBar)
        .animation(reduceMotion ? nil : .smooth, value: showsChrome)
        .animation(reduceMotion ? nil : .smooth, value: session.layout)
        .animation(reduceMotion ? nil : .smooth, value: session.pinnedTileID)
        // TV-scoped binding (not the phone's unscoped one): a stale dismissal never clears a newer picker.
        .sheet(item: TVSwapDismissal.binding(coordinator: coordinator)) { route in
            TVStreamPicker(tileID: route.tileID)
        }
        .confirmationDialog("Close Multiview?", isPresented: $confirmsClose, titleVisibility: .visible) {
            Button("Stop All Streams", role: .destructive) { coordinator.stopAllTiles() }
        } message: {
            Text("This stops and clears every stream.")
        }
        .onChange(of: focus) { _, new in
            if case .crossing(let id, let action) = new {
                focus = .tile(id, action)
            } else if let new {
                lastFocus = new
                chrome.interact()
            } else {
                restartQuietWindow()
            }
        }
        .onChange(of: isPresenting) { restartQuietWindow() }
        .onAppear { chrome.interact() }
        .onDisappear { chrome.cancel() }
    }

    private var isPresenting: Bool { confirmsClose || coordinator.pendingSwapTileID != nil }

    /// For focus outside the tiles and the bar: on the tab bar, or in a sheet or dialog.
    private func restartQuietWindow() {
        if TVMultiviewFocus.startsQuietWindow(isPresenting: isPresenting, chromeVisible: chrome.isVisible) {
            chrome.interact()
        } else {
            chrome.cancel()
        }
    }

    private func tiles(showsChrome: Bool) -> some View {
        let session = coordinator.multiview
        let visible = session.visibleTileIDs.compactMap { session.tile(id: $0) }
        let overlapsCorner = session.layout == .side && TVMultiviewSideLayout.overlapsCorner(count: visible.count)
        let crosses = showsChrome && TVMultiviewFocus.needsCrossing(layout: session.layout, tileCount: visible.count)
        let arrangement =
            switch session.layout {
            case .grid: AnyLayout(MultiviewGridLayout(stacks: false))
            case .focus: AnyLayout(MultiviewFeaturedLayout(alignsTrailing: true))
            case .side: AnyLayout(TVMultiviewSideLayout())
            }
        return arrangement {
            ForEach(Array(visible.enumerated()), id: \.element.id) { index, tile in
                let isPinned = tile.id == session.pinnedTileID
                TVMultiviewTile(
                    tile: tile, index: index, layout: session.layout, isAudible: tile.id == session.audibleTileID,
                    isPinned: isPinned, showsControls: showsChrome,
                    fillsScreen: !showsChrome && (visible.count == 1 || session.layout == .focus && isPinned),
                    isUnderOthers: isPinned && (session.layout == .focus || overlapsCorner),
                    focus: $focus, onAction: { perform($0, on: tile.id) })
                    .overlay(alignment: isPinned ? .trailing : .leading) {
                        if crosses {
                            crossing(from: tile.id).frame(width: 8, height: 100).offset(x: isPinned ? 12 : -12, y: 16)
                        }
                    }
                    .overlay {
                        // Featured: Down from the big tile reaches the small one before the bar, as with more streams.
                        if crosses && isPinned && session.layout == .focus {
                            crossing(from: tile.id).frame(height: 8).offset(y: 100)
                        }
                    }
                    .layoutValue(key: MultiviewFocusKey.self, value: isPinned)
                    .zIndex(isPinned ? 0 : 1)
            }
        }
    }

    private var hiddenLayer: some View {
        Color.clear
            .contentShape(.rect)
            .focusable()
            .focused($hiddenLayerFocused)
            .onTapGesture(perform: reveal)
            .onMoveCommand { _ in reveal() }
            .onExitCommand(perform: reveal)
            .onAppear { hiddenLayerFocused = true }
            .accessibilityHidden(true)
    }

    private func reveal() {
        reclaimsFocus = true
        chrome.interact()
    }

    /// Only after a reveal: opening the tab must leave focus on the tab bar.
    private func reclaimFocus() {
        guard reclaimsFocus else { return }
        reclaimsFocus = false
        let session = coordinator.multiview
        focus = .restored(lastFocus, tileIDs: session.visibleTileIDs) { id in
            session.tile(id: id).map { TVTileAction.actions(for: $0, in: session) } ?? []
        }
    }

    /// Only beside the tile that has focus, so it never catches Up or Down from the other one.
    @ViewBuilder
    private func crossing(from id: UUID) -> some View {
        let session = coordinator.multiview
        if lastFocus?.tileID == id, let pinned = session.pinnedTileID,
            let target = TVMultiviewFocus.acrossCorner(
                from: id, pinned: pinned, tileIDs: session.visibleTileIDs,
                actions: { id in session.tile(id: id).map { TVTileAction.actions(for: $0, in: session) } ?? [] })
        {
            Color.clear
                .focusable()
                .focused($focus, equals: target)
                .accessibilityHidden(true)
        }
    }

    private func perform(_ action: TVTileAction, on id: UUID) {
        chrome.interact()
        // These buttons go away with the click, so focus moves first.
        switch action {
        case .close:
            if let next = TVMultiviewFocus.afterClosing(id, tileIDs: coordinator.multiview.visibleTileIDs) { focus = next }
        case .retry, .tryNext:
            focus = .tile(id, .replace)
        case .pin, .unmute, .replace:
            break
        }
        Task { await action.perform(tileID: id, coordinator: coordinator) }
    }
}
