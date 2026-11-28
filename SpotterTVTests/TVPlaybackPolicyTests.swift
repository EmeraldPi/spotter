import Foundation
import Playback
import SpotterModels
import Testing
@testable import SpotterTV

/// The TV app never opts into the iOS-only player features: its single player keeps today's engine calls.
@MainActor
@Suite struct TVPlaybackPolicyTests {
    @Test func tvSingleUsesStandardPolicyAndTodaysCalls() async {
        let env = PlaybackEnv()  // the same default construction `SpotterTVApp` uses
        env.ready()
        await env.coordinator.play(PlaybackAppFixtures.request("s1"))
        await settle()
        let engine = env.hub.engines[0]
        #expect(engine.policies == ["policy=standard"])
        #expect(engine.seamCalls == ["policy=standard"])  // no "claim", "pip=" or "nativeRendering="
        #expect(engine.claimCount == 0)
    }
}
