#if DEBUG
import Playback
import SpotterModels
import SwiftUI

/// DEBUG four-engine harness (Phase 7 Task 9, non-gating): four Multiview tiles, each a real engine instance, all playing
/// the ONE loopback fixture through the real coordinator and runtime. `requiresValidation: false` (a bypass). This shows
/// "four engine instances on one synthetic HLS feed on the simulator" and nothing more: not four independent provider
/// streams, not hardware decode, not sustained performance, not audible HDMI output.
///
/// The scene context is `.multiview` on every update (never `.games`), so the session stays active. Teardown never
/// synthesizes an active scene: `stopAllTiles()` is foreground-gated, and a backgrounded app has already suspended its engines
/// and, once `tornDown`, never applies another context, so nothing can resume them.
struct TVSurfaceSpikeGridView: View {
    static let tileCount = 4
    let url: URL
    @Environment(\.scenePhase) private var scenePhase
    @State private var coordinator: PlaybackCoordinator?
    @State private var tornDown = false

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            if let coordinator {
                let session = coordinator.multiview
                MultiviewGridLayout {
                    ForEach(Array(session.visibleTileIDs.compactMap { session.tile(id: $0) }.enumerated()), id: \.element.id) { index, tile in
                        TVSpikeTile(controller: tile.controller, index: index, audioOK: coordinator.audioSessionMessage == nil)
                    }
                }
                .ignoresSafeArea()
            }
        }
        .focusable()
        .onExitCommand { tearDown() }
        .onDisappear { tearDown() }
        .onChange(of: scenePhase) { applyContext() }
        .task {
            guard coordinator == nil, !tornDown else { return }
            let created = PlaybackCoordinator(runtime: PlaybackRuntime.live(), requiresValidation: false)
            coordinator = created
            created.start()
            created.restrictSources(to: [PlaybackPreviewData.source])
            applyContext()
            for index in 0..<Self.tileCount {
                // Teardown may have run while this task was being scheduled or suspended: never admit after it.
                if Task.isCancelled || tornDown { created.stopAllTiles(); return }
                await created.addToMultiview(Self.request(url: url, index: index))
                if Task.isCancelled || tornDown { created.stopAllTiles(); return }
                applyContext()
            }
        }
    }

    private func applyContext() {
        guard !tornDown else { return }
        coordinator?.applyContext(selectedTab: .multiview, scenePhase: scenePhase, visibleLimit: MultiviewViewport.televisionLimit)
    }

    private func tearDown() {
        tornDown = true
        coordinator?.stopAllTiles()
    }

    private static func request(url: URL, index: Int) -> PlaybackRequest {
        let source = PlaybackPreviewData.source
        let channel = Channel(
            id: ChannelID(sourceID: source, key: "spike-\(index)"), sourceID: source, name: "Spike \(index)",
            normalizedName: "spike-\(index)", quality: .fhd, streamURL: url)
        let candidate = PlaybackCandidate(channel: channel, sourceName: "Loopback")
        let queue = PlaybackQueue(candidates: [candidate], selected: candidate.id)!
        return PlaybackRequest(game: nil, kind: .name, queue: queue)
    }
}

/// One spike tile: the surface plus a top-leading status line (`spike-status-<i>`), away from the measured center crop.
private struct TVSpikeTile: View {
    let controller: PlaybackController
    let index: Int
    let audioOK: Bool
    @State private var seen: [String] = []

    var body: some View {
        ZStack(alignment: .topLeading) {
            Color.black
            PlaybackSurface(controller: controller)
                .allowsHitTesting(false)
                .onChange(of: controller.status, initial: true) { _, status in
                    let name = "\(status)"
                    if !seen.contains(name) { seen.append(name) }
                }
            TimelineView(.periodic(from: .now, by: 0.5)) { _ in
                let role = controller.activeRole.map { "\($0)" } ?? "none"
                let line = "\(controller.status) · \(role) · audio \(audioOK ? "ok" : "failed") · seen: \(seen.joined(separator: ","))"
                Text(verbatim: line)
                    .font(.system(size: 18, weight: .bold, design: .monospaced))
                    .padding(8)
                    .background(.black.opacity(0.7))
                    .foregroundStyle(.yellow)
                    .accessibilityIdentifier("spike-status-\(index)")
            }
            .padding(24)
        }
    }
}
#endif
