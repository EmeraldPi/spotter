#if DEBUG
import Playback
import SpotterModels
import SwiftUI

/// DEBUG real-engine harness (Phase 7 Task 6): ONE `PlaybackSurface` playing the loopback fixture through the real
/// coordinator, runtime and engine. `requiresValidation: false` (a bypass), so this is no evidence for the
/// validation path. No grid, no tiles. Overlay sits top-leading, away from the video's measured center crop.
struct TVSurfaceSpikeView: View {
    let url: URL
    @Environment(\.scenePhase) private var scenePhase
    /// Created once, retained for the view's lifetime.
    @State private var coordinator: PlaybackCoordinator?
    @State private var tornDown = false
    @State private var seen: [String] = []

    var body: some View {
        ZStack(alignment: .topLeading) {
            Color.black.ignoresSafeArea()
            if let controller = coordinator?.singlePlayer {
                PlaybackSurface(controller: controller)
                    .ignoresSafeArea()
                    .allowsHitTesting(false)
                    .onChange(of: controller.status, initial: true) { _, status in record(status) }
            }
            TimelineView(.periodic(from: .now, by: 0.5)) { _ in
                Text(statusLine)
                    .font(.system(size: 28, weight: .bold, design: .monospaced))
                    .padding(12)
                    .background(.black.opacity(0.7))
                    .foregroundStyle(.yellow)
                    .accessibilityIdentifier("spike-status-0")
            }
            .padding(40)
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
            let request = Self.request(url: url)
            // Teardown may have run while this task was being scheduled: never start after it.
            if Task.isCancelled || tornDown { return }
            await created.play(request)
            // And never leave a player behind if teardown ran during the await.
            if Task.isCancelled || tornDown, let id = created.singlePlayer?.id { created.closeSingle(id: id) }
        }
    }

    private var statusLine: String {
        guard let controller = coordinator?.singlePlayer else { return "no player · none · audio ok · seen: \(seen.joined(separator: ","))" }
        let role = controller.activeRole.map { "\($0)" } ?? "none"
        let audio = coordinator?.audioSessionMessage == nil ? "ok" : "failed"
        return "\(controller.status) · \(role) · audio \(audio) · seen: \(seen.joined(separator: ","))"
    }

    private func record(_ status: PlaybackStatus) {
        let name = "\(status)"
        if !seen.contains(name) { seen.append(name) }
    }

    private func applyContext() {
        coordinator?.applyContext(selectedTab: .games, scenePhase: scenePhase, visibleLimit: MultiviewViewport.televisionLimit)
    }

    /// ID-scoped: closes only the controller this view's coordinator currently presents.
    private func tearDown() {
        tornDown = true
        if let coordinator, let id = coordinator.singlePlayer?.id { coordinator.closeSingle(id: id) }
    }

    private static func request(url: URL) -> PlaybackRequest {
        let source = PlaybackPreviewData.source
        let channel = Channel(
            id: ChannelID(sourceID: source, key: "spike-0"), sourceID: source, name: "Spike 0", normalizedName: "spike-0",
            quality: .fhd, streamURL: url)
        let candidate = PlaybackCandidate(channel: channel, sourceName: "Loopback")
        let queue = PlaybackQueue(candidates: [candidate], selected: candidate.id)!
        return PlaybackRequest(game: nil, kind: .name, queue: queue)
    }
}
#endif
