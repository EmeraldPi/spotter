import Foundation
import Playback
import SpotterModels
import SpotterSearch
import Testing
@testable import Spotter

/// Proves the one-candidate request policy and the real coordinator's validation path for Search channels. These are
/// helper/policy tests, not SwiftUI tap tests.
@MainActor
@Suite(.timeLimit(.minutes(1))) struct SearchPlaybackEntryTests {
    private typealias F = PlaybackAppFixtures

    private static func result(_ key: String, source: SourceID = F.sourceA, url: String? = nil) -> ChannelSearchResult {
        ChannelSearchResult(channel: F.channel(key, source: source, url: url), sourceName: "Source")
    }

    /// A fake engine whose `load` enters a gate the test controls: it records the entry (so the test can await it
    /// deterministically) and suspends until the gate opens. No fixed yield rounds.
    @MainActor private final class GatedEngine: PlaybackEngineDriving {
        let gate: SearchTestGate
        var onEvent: (@MainActor (UUID, PlaybackEngineEvent) -> Void)?
        var volume: Float = 1
        init(gate: SearchTestGate) { self.gate = gate }
        func load(_ candidate: PlaybackCandidate, role: PlaybackOutputRole, autoplay: Bool, attemptID: UUID) async throws {
            try await gate.wait()
        }
        func retryLiveSourceRecovery() -> Bool { false }
        func play() {}
        func pause() {}
        func stop() {}
    }

    /// A real coordinator (validation required) over a no-op runtime and gated fake engines.
    @MainActor private final class Env {
        let loadGate = SearchTestGate(open: false)
        private(set) var enginesCreated = 0
        let coordinator: PlaybackCoordinator

        init() {
            let gate = loadGate
            var created = 0
            let factory: @MainActor (PlaybackRequest) -> PlaybackController = { request in
                PlaybackController(
                    request: request,
                    engineFactory: { _ in
                        created += 1
                        return GatedEngine(gate: gate)
                    })
            }
            coordinator = PlaybackCoordinator(
                runtime: PreviewPlaybackRuntime(), multiview: MultiviewSession(controllerFactory: factory),
                controllerFactory: factory, requiresValidation: true)
            coordinator.applyContext(selectedTab: .search, scenePhase: .active, visibleLimit: 2)
            coordinator.restrictSources(to: [F.sourceA])
            createdCount = { created }
        }

        var createdCount: @MainActor () -> Int = { 0 }
        var engines: Int { createdCount() }
    }

    @Test func tappedSecondChannelIsOnlyCandidate() {
        let results = [Self.result("first"), Self.result("second")]
        let request = SearchPlaybackEntry.request(for: results[1])
        #expect(request.queue.current.channel.id == results[1].id)
        #expect(request.queue.current.sourceName == "Source")
        #expect(request.queue.current.channel.sourceID == F.sourceA)
        #expect(request.game == nil)
        #expect(request.kind == .name)
        #expect(request.queue.remainingCandidates.count == 1)
        #expect(request.queue.next() == nil)
    }

    @Test func noURLRewrite() {
        for raw in ["https://a.example.invalid/live/1.ts?token=abc&x=1", "https://a.example.invalid/hls/1.m3u8?k=v"] {
            let request = SearchPlaybackEntry.request(for: Self.result("c", url: raw))
            #expect(request.queue.current.channel.streamURL.absoluteString == raw)
        }
    }

    @Test func permittedSearchChannelStartsOnlyAfterValidation() async {
        let env = Env()
        let channel = Self.result("c1")
        await env.coordinator.play(SearchPlaybackEntry.request(for: channel))
        // Requested, but nothing may load before validation: no engine exists and the gate was never entered.
        #expect(env.coordinator.requestedChannelIDs.contains(channel.id))
        #expect(env.engines == 0)
        #expect(await env.loadGate.entered == 0)

        env.coordinator.reconcileChannels([channel.id: channel.channel], completeSources: [F.sourceA])
        await env.loadGate.untilEntered(1)  // deterministic: resumes exactly when the engine's load begins
        #expect(await env.loadGate.entered == 1)
        #expect(env.engines == 1)
        #expect(env.coordinator.singlePlayer?.currentCandidate.channel.id == channel.id)
        await env.loadGate.open()
    }

    @Test func disabledSearchSourceIsRefusedWithoutEngineStart() async {
        let env = Env()
        let channel = Self.result("c1", source: F.sourceB)
        await env.coordinator.play(SearchPlaybackEntry.request(for: channel))
        env.coordinator.reconcileChannels([channel.id: channel.channel], completeSources: [F.sourceB])
        await settle()
        #expect(env.coordinator.problem == .sourceUnavailable)
        #expect(env.coordinator.singlePlayer == nil)
        #expect(await env.loadGate.entered == 0)
        #expect(env.engines == 0)
    }
}
