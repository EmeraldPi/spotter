import Foundation
import Playback
import SpotterModels
import SpotterSearch
import Testing
@testable import Spotter

/// Proves the one-candidate request policy and the real coordinator's validation path for Search channels. These are
/// helper/policy tests, not SwiftUI tap tests.
@MainActor
@Suite struct SearchPlaybackEntryTests {
    private typealias F = PlaybackAppFixtures

    private static func result(_ key: String, source: SourceID = F.sourceA, url: String? = nil) -> ChannelSearchResult {
        ChannelSearchResult(channel: F.channel(key, source: source, url: url), sourceName: "Source")
    }

    /// A real coordinator (validation required) over a no-op runtime and recording fake engines.
    @MainActor private final class Env {
        let hub = FakeEngineHub()
        let coordinator: PlaybackCoordinator

        init() {
            let hub = hub
            let factory: @MainActor (PlaybackRequest) -> PlaybackController = {
                PlaybackController(request: $0, engineFactory: hub.make)
            }
            coordinator = PlaybackCoordinator(
                runtime: PreviewPlaybackRuntime(), multiview: MultiviewSession(controllerFactory: factory),
                controllerFactory: factory, requiresValidation: true)
            coordinator.applyContext(selectedTab: .search, scenePhase: .active, visibleLimit: 2)
            coordinator.restrictSources(to: [F.sourceA])
        }

        var loads: Int { hub.engines.reduce(0) { $0 + $1.loadCount } }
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
        let request = SearchPlaybackEntry.request(for: channel)
        await env.coordinator.play(request)
        await settle()
        #expect(env.coordinator.requestedChannelIDs.contains(channel.id))
        #expect(env.loads == 0)

        env.coordinator.reconcileChannels([channel.id: channel.channel], completeSources: [F.sourceA])
        await settle()
        #expect(env.loads == 1)
        #expect(env.coordinator.singlePlayer?.currentCandidate.channel.id == channel.id)
    }

    @Test func disabledSearchSourceIsRefusedWithoutEngineStart() async {
        let env = Env()
        let channel = Self.result("c1", source: F.sourceB)
        await env.coordinator.play(SearchPlaybackEntry.request(for: channel))
        env.coordinator.reconcileChannels([channel.id: channel.channel], completeSources: [F.sourceB])
        await settle()
        #expect(env.coordinator.problem == .sourceUnavailable)
        #expect(env.coordinator.singlePlayer == nil)
        #expect(env.loads == 0)
        #expect(env.hub.engines.isEmpty)
    }
}
