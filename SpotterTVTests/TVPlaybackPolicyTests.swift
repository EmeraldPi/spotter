import Foundation
import Playback
import SpotterModels
import Testing
@testable import SpotterTV

/// The TV single player gets tracks and media facts, and none of the iOS-only player features.
@MainActor
@Suite struct TVPlaybackPolicyTests {
    @Test func tvSingleOnlyAddsMediaReporting() async {
        let env = PlaybackEnv(singlePolicy: TVPlayerPolicy.single)  // what `SpotterTVApp` passes
        env.ready()
        await env.coordinator.play(PlaybackAppFixtures.request("s1"))
        await settle()
        let engine = env.hub.engines[0]
        #expect(engine.seamCalls == ["policy=mediaReporting"])  // no "claim", "pip=" or "nativeRendering="
        #expect(engine.claimCount == 0)
    }

    @Test func trackPicksRoundTripInTheTracksDemo() async throws {
        let coordinator = PlaybackCoordinator.preview(scenario: .tracks, singlePolicy: TVPlayerPolicy.single)
        coordinator.restrictSources(to: [PlaybackAppFixtures.sourceA])
        coordinator.applyContext(selectedTab: .games, scenePhase: .active, visibleLimit: 4)
        await coordinator.play(PlaybackAppFixtures.request("s1"))
        await settle()
        let controller = try #require(coordinator.singlePlayer)
        controller.selectSubtitle(id: 4)
        controller.selectAudio(id: 2)
        await settle()
        #expect(controller.selectedSubtitleID == 4)
        #expect(controller.subtitleOwnership == .overlay)
        #expect(controller.selectedAudioID == 2)
        #expect(controller.mediaFacts.videoCodec == "h264")
    }

    @Test func movingBetweenControlsUsesTheNormalWindow() {
        #expect(TVPlayerPolicy.window(from: .playPause, to: .mute, isShown: true) == .normal)
        #expect(TVPlayerPolicy.window(from: .audio, to: .mute, isShown: true) == .normal)
    }

    @Test func aTrackMenuKeepsTheControlsUpWhileItIsOpen() {
        #expect(TVPlayerPolicy.window(from: .mute, to: .subtitles, isShown: true) == .menu)
        #expect(TVPlayerPolicy.window(from: .subtitles, to: nil, isShown: true) == .menu)
        // The menu closed: back to the normal window.
        #expect(TVPlayerPolicy.window(from: nil, to: .subtitles, isShown: true) == .normal)
    }

    @Test func removedControlsAreNeverRevealedByLosingFocus() {
        #expect(TVPlayerPolicy.window(from: .audio, to: nil, isShown: false) == nil)
        #expect(TVPlayerPolicy.window(from: .playPause, to: nil, isShown: true) == nil)
    }
}
